#import "VirtualDisplayBridge.h"

// Shapes of the private classes, as reported by the Objective-C runtime on macOS 27.
// Protocols carry the method signatures without creating link-time references to the classes.
@protocol SHDescriptor <NSObject>
@property (nonatomic) uint32_t vendorID;
@property (nonatomic) uint32_t productID;
@property (nonatomic) uint32_t serialNum;
@property (nonatomic, strong) NSString *name;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) uint32_t maxPixelsWide;
@property (nonatomic) uint32_t maxPixelsHigh;
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@protocol SHMode <NSObject>
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate;
@end

@protocol SHSettings <NSObject>
@property (nonatomic, strong) NSArray *modes;
@property (nonatomic) uint32_t hiDPI;
@end

@protocol SHDisplay <NSObject>
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property (nonatomic, readonly) uint32_t displayID;
@end

static NSString *const kDisplay = @"CGVirtualDisplay";
static NSString *const kDescriptor = @"CGVirtualDisplayDescriptor";
static NSString *const kSettings = @"CGVirtualDisplaySettings";
static NSString *const kMode = @"CGVirtualDisplayMode";

static NSError *SHError(NSString *message) {
    return [NSError errorWithDomain:@"SharplyVirtualDisplay"
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey : message}];
}

static NSString *SHText(NSString *vietnamese, NSString *english) {
    NSString *language = [NSBundle preferredLocalizationsFromArray:@[ @"en", @"vi" ]
                                                    forPreferences:NSLocale.preferredLanguages].firstObject;
    return [language isEqualToString:@"vi"] ? vietnamese : english;
}

static NSString *SHMissingPart(void) {
    NSDictionary<NSString *, NSArray<NSString *> *> *needed = @{
        kDisplay : @[ @"initWithDescriptor:", @"applySettings:", @"displayID" ],
        kDescriptor : @[
            @"setVendorID:", @"setProductID:", @"setSerialNum:", @"setName:", @"setSizeInMillimeters:",
            @"setMaxPixelsWide:", @"setMaxPixelsHigh:", @"setRedPrimary:", @"setGreenPrimary:",
            @"setBluePrimary:", @"setWhitePoint:", @"setQueue:"
        ],
        kSettings : @[ @"setModes:", @"setHiDPI:" ],
        kMode : @[ @"initWithWidth:height:refreshRate:" ],
    };
    for (NSString *name in needed) {
        Class cls = NSClassFromString(name);
        if (cls == Nil) return name;
        for (NSString *selector in needed[name]) {
            if (![cls instancesRespondToSelector:NSSelectorFromString(selector)]) {
                return [NSString stringWithFormat:@"%@ %@", name, selector];
            }
        }
    }
    return nil;
}

static id<SHDescriptor> SHMakeDescriptor(NSString *name, uint32_t width, uint32_t height, CGSize millimeters) {
    id<SHDescriptor> descriptor = [[NSClassFromString(kDescriptor) alloc] init];
    descriptor.queue = dispatch_get_main_queue();
    descriptor.name = name;
    // Made-up identity. The product number follows the size so macOS keeps settings per size apart.
    descriptor.vendorID = 0x5348;
    descriptor.productID = width & 0xFFFF;
    descriptor.serialNum = 1;
    descriptor.sizeInMillimeters = millimeters;
    descriptor.maxPixelsWide = width * 2;
    descriptor.maxPixelsHigh = height * 2;
    return descriptor;
}

static id<SHSettings> SHMakeSettings(uint32_t width, uint32_t height, double refreshRate) {
    Class modeClass = NSClassFromString(kMode);
    id points = [(id<SHMode>)[modeClass alloc] initWithWidth:width height:height refreshRate:refreshRate];
    id pixels = [(id<SHMode>)[modeClass alloc] initWithWidth:width * 2
                                                      height:height * 2
                                                 refreshRate:refreshRate];
    if (points == nil || pixels == nil) return nil;
    id<SHSettings> settings = [[NSClassFromString(kSettings) alloc] init];
    settings.hiDPI = 1;
    // Both sizes are listed so macOS can derive the 2x mode from either; the app then picks it explicitly.
    settings.modes = @[ points, pixels ];
    return settings;
}

@implementation SHVirtualDisplay {
    id<SHDisplay> _display;
}

+ (NSString *)unavailableReason {
    NSString *missing = SHMissingPart();
    if (missing != nil) {
        return [NSString stringWithFormat:SHText(@"Bản macOS này thiếu %@ nên không tạo được màn ảo.",
                                                 @"This macOS version lacks %@, so HiDPI is unavailable."), missing];
    }
    @try {
        if (SHMakeDescriptor(@"Sharply", 1280, 720, CGSizeMake(600, 340)) == nil ||
            SHMakeSettings(1280, 720, 60) == nil) {
            return SHText(@"macOS không cho tạo cấu hình màn ảo.", @"macOS refused the virtual display setup.");
        }
    } @catch (NSException *exception) {
        return [NSString stringWithFormat:SHText(@"macOS báo lỗi khi tạo cấu hình màn ảo: %@",
                                                 @"macOS failed to prepare the virtual display: %@"), exception.name];
    }
    return nil;
}

- (instancetype)initWithName:(NSString *)name
                       width:(uint32_t)width
                      height:(uint32_t)height
                 refreshRate:(double)refreshRate
           sizeInMillimeters:(CGSize)sizeInMillimeters
                         red:(CGPoint)red
                       green:(CGPoint)green
                        blue:(CGPoint)blue
                       white:(CGPoint)white
                       error:(NSError **)error {
    if (!(self = [super init])) return nil;

    NSString *problem = [SHVirtualDisplay unavailableReason];
    if (problem == nil) {
        @try {
            // Drain temporaries now, so releasing this object really removes the display.
            @autoreleasepool {
                id<SHDescriptor> descriptor = SHMakeDescriptor(name, width, height, sizeInMillimeters);
                descriptor.redPrimary = red;
                descriptor.greenPrimary = green;
                descriptor.bluePrimary = blue;
                descriptor.whitePoint = white;
                id display = [(id<SHDisplay>)[NSClassFromString(kDisplay) alloc] initWithDescriptor:descriptor];
                if (display == nil) {
                    problem = SHText(@"macOS từ chối tạo màn ảo.", @"macOS refused to create the virtual display.");
                } else if (![(id<SHDisplay>)display applySettings:SHMakeSettings(width, height, refreshRate)]) {
                    problem = SHText(@"macOS từ chối cỡ hoặc tần số quét của màn ảo.",
                                     @"macOS refused this size or refresh rate.");
                } else if ([(id<SHDisplay>)display displayID] == kCGNullDirectDisplay) {
                    problem = SHText(@"macOS không cấp số hiệu cho màn ảo.", @"macOS gave the virtual display no number.");
                } else {
                    _display = display;
                }
            }
        } @catch (NSException *exception) {
            problem = [NSString stringWithFormat:SHText(@"macOS báo lỗi khi tạo màn ảo: %@",
                                                        @"macOS failed to create the virtual display: %@"), exception.name];
        }
    }
    if (problem != nil) {
        if (error != NULL) *error = SHError(problem);
        return nil;
    }
    _displayID = _display.displayID;
    return self;
}

@end
