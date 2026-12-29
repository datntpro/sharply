#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Wraps the undocumented CGVirtualDisplay classes. They are looked up at run time, never linked,
/// so a macOS version without them gives an error instead of a crash at launch.
NS_SWIFT_UI_ACTOR
@interface SHVirtualDisplay : NSObject

/// The reason virtual displays cannot be used on this Mac, or nil if everything needed is present.
/// Builds the configuration objects but never creates a display.
+ (nullable NSString *)unavailableReason;

/// Creates a virtual display. It exists until this object is released or the process ends.
/// `width` and `height` are in points; the frame buffer has twice as many pixels per side.
- (nullable instancetype)initWithName:(NSString *)name
                                width:(uint32_t)width
                               height:(uint32_t)height
                          refreshRate:(double)refreshRate
                    sizeInMillimeters:(CGSize)sizeInMillimeters
                                  red:(CGPoint)red
                                green:(CGPoint)green
                                 blue:(CGPoint)blue
                                white:(CGPoint)white
                                error:(NSError **)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) CGDirectDisplayID displayID;

@end

NS_ASSUME_NONNULL_END
