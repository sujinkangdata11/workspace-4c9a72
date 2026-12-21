#import "VisionBridge.h"
#import <AVFoundation/AVFoundation.h>

@implementation StudioMovieWriter {
    AVAssetWriter *_writer;
    AVAssetWriterInput *_input;
    AVAssetWriterInputPixelBufferAdaptor *_adaptor;
    NSInteger _width, _height;
}
- (instancetype)initWithURL:(NSURL *)url width:(NSInteger)width height:(NSInteger)height error:(NSError **)error {
    self = [super init];
    if (!self) return nil;
    _width = width; _height = height;
    _writer = [[AVAssetWriter alloc] initWithURL:url fileType:AVFileTypeMPEG4 error:error];
    if (!_writer) return nil;
    NSDictionary *settings = @{ AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(width), AVVideoHeightKey: @(height), AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @5000000, AVVideoExpectedSourceFrameRateKey: @24, AVVideoMaxKeyFrameIntervalKey: @24}, AVVideoColorPropertiesKey: @{ AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2 }};
    _input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
    _input.expectsMediaDataInRealTime = NO;
    _adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:_input sourcePixelBufferAttributes:@{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32ARGB), (id)kCVPixelBufferWidthKey: @(width), (id)kCVPixelBufferHeightKey: @(height), (id)kCVPixelBufferCGImageCompatibilityKey: @YES, (id)kCVPixelBufferCGBitmapContextCompatibilityKey: @YES}];
    if (![_writer canAddInput:_input]) return nil;
    [_writer addInput:_input];
    _writer.shouldOptimizeForNetworkUse = YES;
    if (![_writer startWriting]) { if (error) *error = _writer.error; return nil; }
    [_writer startSessionAtSourceTime:kCMTimeZero];
    return self;
}
- (BOOL)appendImage:(CGImageRef)image frame:(NSInteger)frame error:(NSError **)error {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:15];
    while (!_input.readyForMoreMediaData && _writer.status == AVAssetWriterStatusWriting && deadline.timeIntervalSinceNow > 0) [NSThread sleepForTimeInterval:0.002];
    if (!_input.readyForMoreMediaData || _writer.status != AVAssetWriterStatusWriting) { if (error) *error = _writer.error ?: [NSError errorWithDomain:@"ClipartStudio" code:11 userInfo:@{NSLocalizedDescriptionKey: @"영상 인코더 응답 시간이 초과되었습니다."}]; return NO; }
    CVPixelBufferRef buffer = NULL;
    if (CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, _adaptor.pixelBufferPool, &buffer) != kCVReturnSuccess) return NO;
    CVPixelBufferLockBaseAddress(buffer, 0);
    CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(buffer), _width, _height, 8, CVPixelBufferGetBytesPerRow(buffer), color, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(color);
    if (!context) { CVPixelBufferUnlockBaseAddress(buffer, 0); CVPixelBufferRelease(buffer); return NO; }
    CGContextDrawImage(context, CGRectMake(0, 0, _width, _height), image);
    CGContextRelease(context);
    CVPixelBufferUnlockBaseAddress(buffer, 0);
    BOOL ok = [_adaptor appendPixelBuffer:buffer withPresentationTime:CMTimeMake(frame, 24)];
    CVPixelBufferRelease(buffer);
    if (!ok && error) *error = _writer.error;
    return ok;
}
- (BOOL)finishFrames:(NSInteger)frames error:(NSError **)error {
    [_writer endSessionAtSourceTime:CMTimeMake(frames, 24)];
    [_input markAsFinished];
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [_writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(semaphore); }];
    if (dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)) != 0) { [_writer cancelWriting]; return NO; }
    if (_writer.status != AVAssetWriterStatusCompleted) { if (error) *error = _writer.error; return NO; }
    // AVFoundation may leave its own fast-start scratch file after completion.
    NSURL *parent = _writer.outputURL.URLByDeletingLastPathComponent;
    NSString *prefix = [_writer.outputURL.lastPathComponent stringByAppendingString:@".sb-"];
    for (NSURL *candidate in [[NSFileManager defaultManager] contentsOfDirectoryAtURL:parent includingPropertiesForKeys:nil options:0 error:nil]) {
        if ([candidate.lastPathComponent hasPrefix:prefix]) [[NSFileManager defaultManager] removeItemAtURL:candidate error:nil];
    }
    return YES;
}
- (void)cancel { [_writer cancelWriting]; }
@end
