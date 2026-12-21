#import "VisionBridge.h"
#import <Vision/Vision.h>
#import <CoreImage/CoreImage.h>

// The caller owns the surrounding autorelease pool. Draining an inner pool here
// can destroy an NSError before Swift retains the error returned through this pointer.
CGImageRef StudioCutout(CGImageRef image, NSError **error) {
    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
    VNGenerateForegroundInstanceMaskRequest *request = [VNGenerateForegroundInstanceMaskRequest new];
    if (![handler performRequests:@[request] error:error]) return NULL;
    VNInstanceMaskObservation *observation = request.results.firstObject;
    if (observation == nil || observation.allInstances.count == 0) {
        if (error) *error = [NSError errorWithDomain:@"ClipartStudio" code:1 userInfo:@{NSLocalizedDescriptionKey: @"피사체를 찾지 못했습니다. 배경 제거를 끄거나 투명 PNG를 사용해 주세요."}];
        return NULL;
    }
    CVPixelBufferRef buffer = [observation generateMaskedImageOfInstances:observation.allInstances fromRequestHandler:handler croppedToInstancesExtent:NO error:error];
    if (buffer == NULL) return NULL;
    CIImage *ci = [CIImage imageWithCVPixelBuffer:buffer];
    CIContext *context = [CIContext contextWithOptions:@{kCIContextCacheIntermediates: @NO}];
    CGImageRef result = [context createCGImage:ci fromRect:ci.extent];
    CVPixelBufferRelease(buffer);
    return result;
}
