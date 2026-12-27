#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A Qt Quick child of a UIKit view. All methods and callbacks run on the main thread.
NS_SWIFT_UI_ACTOR
@interface TGNativePages : NSObject
- (nullable instancetype)init;
@property (nonatomic, readonly) UIView *canvas;
@property (nonatomic, copy, nullable) void (^outbound)(NSString *);
@property (nonatomic, copy, nullable) void (^shown)(BOOL);
@property (nonatomic, copy, nullable) void (^unhandledBack)(void);
@property (nonatomic, copy, nullable) void (^rendererFailed)(void);
- (BOOL)receive:(NSString *)json address:(NSString *)address;
- (BOOL)control:(NSString *)action;
/// How many items the stage holds: they must not grow from one page to the next (tests).
@property (nonatomic, readonly) NSInteger itemCount;
@end

NS_ASSUME_NONNULL_END
