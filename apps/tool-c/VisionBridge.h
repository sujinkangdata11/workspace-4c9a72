#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
NS_ASSUME_NONNULL_BEGIN
CGImageRef _Nullable StudioCutout(CGImageRef image, NSError **error) CF_RETURNS_RETAINED;
@interface StudioMovieWriter : NSObject
- (nullable instancetype)initWithURL:(NSURL *)url width:(NSInteger)width height:(NSInteger)height error:(NSError **)error;
- (BOOL)appendImage:(CGImageRef)image frame:(NSInteger)frame error:(NSError **)error;
- (BOOL)finishFrames:(NSInteger)frames error:(NSError **)error;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
