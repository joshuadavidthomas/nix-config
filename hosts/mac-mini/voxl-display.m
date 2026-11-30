// Minimal macOS CGVirtualDisplay daemon for headless voxl streaming.
// Exposes a 60 Hz HiDPI (2x Retina) virtual display with a dense grid of 16:10,
// MacBook Pro (fullscreen and browser-windowed), 16:9, and split-screen modes so
// `voxl --enable-resize=true` matches the viewer's browser without letterboxing.

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>

@interface CGVirtualDisplayMode : NSObject
@property(readonly, nonatomic) unsigned int width;
@property(readonly, nonatomic) unsigned int height;
@property(readonly, nonatomic) double refreshRate;
- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned int hiDPI;
@property(nonatomic) unsigned int rotation;
@property(strong, nonatomic) NSArray<CGVirtualDisplayMode *> *modes;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property(strong, nonatomic) NSString *name;
@property(nonatomic) unsigned int vendorID;
@property(nonatomic) unsigned int productID;
@property(nonatomic) unsigned int serialNum;
@property(nonatomic) unsigned int maxPixelsWide;
@property(nonatomic) unsigned int maxPixelsHigh;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) CGPoint redPrimary;
@property(nonatomic) CGPoint greenPrimary;
@property(nonatomic) CGPoint bluePrimary;
@property(nonatomic) CGPoint whitePoint;
@property(strong, nonatomic) dispatch_queue_t queue;
@property(copy, nonatomic) void (^terminationHandler)(id display, id error);
@end

@interface CGVirtualDisplay : NSObject
@property(readonly, nonatomic) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

typedef struct {
  unsigned int w; // logical points
  unsigned int h; // logical points
} LogicalMode;

// 60 Hz HiDPI modes (registered at 2x backing pixels). The first entry is the
// default mode activated on startup.
static const LogicalMode kModes[] = {
    // Default (14" MacBook Pro 16:10)
    {1512, 945},
    // MacBook Pro 14" & 16" fullscreen (~1.54:1)
    {1352, 878},
    {1512, 982},
    {1624, 1054},
    {1728, 1118},
    {1800, 1168},
    {2056, 1328},
    // MacBook Pro 14" & 16" windowed browser (menu bar + browser chrome)
    {1512, 840},
    {1512, 864},
    {1512, 888},
    {1512, 912},
    {1728, 960},
    {1728, 984},
    {1728, 1008},
    {1728, 1032},
    {1440, 780},
    {1440, 810},
    {1440, 840},
    {1440, 870},
    {1680, 920},
    {1680, 960},
    {1680, 1000},
    {1800, 1020},
    {1800, 1060},
    // Standard 16:10
    {1024, 640},
    {1152, 720},
    {1280, 800},
    {1344, 840},
    {1440, 900},
    {1536, 960},
    {1600, 1000},
    {1680, 1050},
    {1728, 1080},
    {1800, 1125},
    {1920, 1200},
    // Standard 16:9 & wide browser windows
    {1280, 720},
    {1366, 768},
    {1600, 900},
    {1792, 1008},
    {1920, 960},
    {1920, 1000},
    {1920, 1080},
    // Split-screen / 4:3 / compact windows
    {900, 900},
    {1024, 768},
    {1080, 960},
    {1152, 864},
    {1200, 1000},
    {1280, 960},
    {1400, 1050},
};

static void select_default_hidpi_mode(CGDirectDisplayID displayID,
                                      unsigned int wantW, unsigned int wantH) {
  CFArrayRef all = CGDisplayCopyAllDisplayModes(displayID, NULL);
  if (!all) {
    return;
  }
  CFIndex n = CFArrayGetCount(all);
  for (CFIndex i = 0; i < n; i++) {
    CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(all, i);
    if (CGDisplayModeGetWidth(m) == wantW &&
        CGDisplayModeGetHeight(m) == wantH &&
        CGDisplayModeGetPixelWidth(m) == wantW * 2 &&
        CGDisplayModeGetPixelHeight(m) == wantH * 2) {
      CGError err = CGDisplaySetDisplayMode(displayID, m, NULL);
      if (err == kCGErrorSuccess) {
        fprintf(stderr,
                "voxl-display: set default mode %ux%u pts (%ux%u px HiDPI @ 60 Hz)\n",
                wantW, wantH, wantW * 2, wantH * 2);
      } else {
        fprintf(stderr, "voxl-display: CGDisplaySetDisplayMode failed: %d\n",
                err);
      }
      break;
    }
  }
  CFRelease(all);
}

int main(void) {
  setvbuf(stderr, NULL, _IOLBF, 0);

  @autoreleasepool {
    CGVirtualDisplayDescriptor *desc =
        [[CGVirtualDisplayDescriptor alloc] init];
    desc.name = @"Voxl Display";
    desc.vendorID = 0x5658;
    desc.productID = 0x0001;
    desc.serialNum = 1;
    desc.maxPixelsWide = 4112;
    desc.maxPixelsHigh = 2658;
    desc.sizeInMillimeters = CGSizeMake(345.0, 215.0);
    desc.redPrimary = CGPointMake(0.64, 0.33);
    desc.greenPrimary = CGPointMake(0.30, 0.60);
    desc.bluePrimary = CGPointMake(0.15, 0.06);
    desc.whitePoint = CGPointMake(0.3127, 0.3290);
    desc.queue = dispatch_get_main_queue();
    desc.terminationHandler = ^(id display, id error) {
      (void)display;
      fprintf(stderr, "voxl-display: terminated by WindowServer (%s)\n",
              error ? [[error description] UTF8String] : "no error");
      exit(1);
    };

    static CGVirtualDisplay *display = nil;
    display = [[CGVirtualDisplay alloc] initWithDescriptor:desc];
    if (!display || display.displayID == 0) {
      fprintf(stderr, "voxl-display: failed to create CGVirtualDisplay\n");
      return 1;
    }

    NSMutableArray<CGVirtualDisplayMode *> *modes = [NSMutableArray array];
    size_t count = sizeof(kModes) / sizeof(kModes[0]);
    for (size_t i = 0; i < count; i++) {
      // With hiDPI = 1, CoreGraphics doubles each WxH logical mode into a
      // usable 2x HiDPI mode (2W x 2H pixels) as long as 2W <= maxPixelsWide
      // and 2H <= maxPixelsHigh.
      CGVirtualDisplayMode *m =
          [[CGVirtualDisplayMode alloc] initWithWidth:kModes[i].w
                                               height:kModes[i].h
                                          refreshRate:60.0];
      if (m) {
        [modes addObject:m];
      }
    }

    CGVirtualDisplaySettings *settings =
        [[CGVirtualDisplaySettings alloc] init];
    settings.hiDPI = 1;
    settings.rotation = 0;
    settings.modes = modes;

    if (![display applySettings:settings]) {
      fprintf(stderr, "voxl-display: applySettings failed\n");
      return 1;
    }

    fprintf(stderr,
            "voxl-display: created display %u with %lu 60 Hz HiDPI modes\n",
            display.displayID, (unsigned long)modes.count);
    select_default_hidpi_mode(display.displayID, kModes[0].w, kModes[0].h);

    signal(SIGTERM, SIG_IGN);
    signal(SIGINT, SIG_IGN);
    static dispatch_source_t termSrc;
    static dispatch_source_t intSrc;
    void (^shutdown)(void) = ^{
      fprintf(stderr, "voxl-display: shutting down\n");
      display = nil;
      exit(0);
    };
    termSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0,
                                     dispatch_get_main_queue());
    dispatch_source_set_event_handler(termSrc, shutdown);
    dispatch_resume(termSrc);
    intSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0,
                                    dispatch_get_main_queue());
    dispatch_source_set_event_handler(intSrc, shutdown);
    dispatch_resume(intSrc);
  }

  dispatch_main();
  return 0;
}
