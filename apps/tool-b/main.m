#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
@interface Studio:NSObject<NSApplicationDelegate,WKUIDelegate,WKScriptMessageHandler,WKNavigationDelegate>
@property(strong) NSWindow *window;
@property(strong) WKWebView *web;
@property BOOL testing;
@end
@implementation Studio
-(NSMenu*)menu:(NSString*)title {
 NSMenuItem *item=[NSApp.mainMenu addItemWithTitle:title action:nil keyEquivalent:@""];
 item.submenu=[[NSMenu alloc]initWithTitle:title];return item.submenu;
}
-(void)applicationDidFinishLaunching:(NSNotification*)note{
 NSApp.mainMenu=[NSMenu new];
 NSMenu *m=[self menu:@"목업 스튜디오"];
 [m addItemWithTitle:@"목업 스튜디오 정보" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
 [m addItemWithTitle:@"가리기" action:@selector(hide:) keyEquivalent:@"h"];
 [m addItemWithTitle:@"종료" action:@selector(terminate:) keyEquivalent:@"q"];
 m=[self menu:@"파일"];
 [m addItemWithTitle:@"목업 PNG 저장…" action:@selector(saveMock:) keyEquivalent:@"s"].target=self;
 [m addItemWithTitle:@"평면 PNG 저장…" action:@selector(saveArt:) keyEquivalent:@"S"].target=self;
 [m addItemWithTitle:@"창 닫기" action:@selector(performClose:) keyEquivalent:@"w"];
 m=[self menu:@"편집"];
 [m addItemWithTitle:@"오려두기" action:@selector(cut:) keyEquivalent:@"x"];
 [m addItemWithTitle:@"복사" action:@selector(copy:) keyEquivalent:@"c"];
 [m addItemWithTitle:@"붙여넣기" action:@selector(paste:) keyEquivalent:@"v"];
 [m addItemWithTitle:@"모두 선택" action:@selector(selectAll:) keyEquivalent:@"a"];
 WKWebViewConfiguration *cfg=[WKWebViewConfiguration new];
 [cfg.userContentController addScriptMessageHandler:self name:@"png"];
 [cfg.userContentController addScriptMessageHandler:self name:@"folder"];
 [cfg.userContentController addScriptMessageHandler:self name:@"video"];
 self.web=[[WKWebView alloc]initWithFrame:NSZeroRect configuration:cfg];
 _web.UIDelegate=self;_web.navigationDelegate=self;
 NSRect r=NSScreen.mainScreen.visibleFrame;
 self.window=[[NSWindow alloc]initWithContentRect:NSMakeRect(0,0,MIN(1520,r.size.width-32),MIN(1020,r.size.height-55)) styleMask:15 backing:NSBackingStoreBuffered defer:NO];
 _window.title=@"핑크크리스마스 목업 스튜디오";_window.minSize=NSMakeSize(850,600);_window.contentView=_web;
 [_window center];_window.releasedWhenClosed=NO;
 if(!_testing){[_window setFrameAutosaveName:@"PinkStudio"];[_window makeKeyAndOrderFront:nil];[NSApp activateIgnoringOtherApps:YES];}
 else dispatch_after(dispatch_time(DISPATCH_TIME_NOW,60*NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(4);});
 NSURL *page=[NSBundle.mainBundle URLForResource:@"studio" withExtension:@"html"];
 [_web loadFileURL:page allowingReadAccessToURL:page];
}
-(BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)app{return YES;}
-(void)saveMock:(id)sender{[_web evaluateJavaScript:@"document.getElementById('save').click()" completionHandler:nil];}
-(void)saveArt:(id)sender{[_web evaluateJavaScript:@"document.getElementById('flat').click()" completionHandler:nil];}
-(void)webView:(WKWebView*)w runOpenPanelWithParameters:(WKOpenPanelParameters*)params initiatedByFrame:(WKFrameInfo*)frame completionHandler:(void (^)(NSArray<NSURL*>*))done{
 NSOpenPanel *p=[NSOpenPanel openPanel];p.allowedContentTypes=@[UTTypePNG,UTTypeJPEG,UTTypeWebP,UTTypeAudio];p.allowsMultipleSelection=params.allowsMultipleSelection;
 [p beginSheetModalForWindow:_window completionHandler:^(NSModalResponse r){done(r==NSModalResponseOK?p.URLs:nil);}];
}
-(void)webView:(WKWebView*)w runJavaScriptAlertPanelWithMessage:(NSString*)msg initiatedByFrame:(WKFrameInfo*)frame completionHandler:(void (^)(void))done{
 NSAlert *a=[NSAlert new];a.messageText=msg;[a beginSheetModalForWindow:_window completionHandler:^(NSModalResponse r){done();}];
}
-(void)chooseFolder{
 NSOpenPanel *p=[NSOpenPanel openPanel];p.canChooseDirectories=YES;p.canChooseFiles=NO;p.allowsMultipleSelection=NO;p.message=@"일러스트가 들어 있는 상위 폴더를 선택하세요.";
 [p beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result){
  if(result!=NSModalResponseOK)return;NSURL *root=p.URL;[self.web evaluateJavaScript:@"document.getElementById('status').textContent='폴더를 읽고 있습니다…'" completionHandler:nil];
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
   NSMutableDictionary *groups=[NSMutableDictionary dictionary];for(NSString *k in @[@"main",@"deco",@"frame",@"bg",@"other"])groups[k]=[NSMutableArray array];
   NSDirectoryEnumerator *it=[NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:@[NSURLIsRegularFileKey] options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
   for(NSURL *url in it){NSString *ext=url.pathExtension.lowercaseString;if(![@[@"png",@"jpg",@"jpeg",@"webp"] containsObject:ext])continue;
    NSString *s=[[url.path substringFromIndex:MIN(root.path.length,url.path.length)] lowercaseString];NSString *kind=@"other";
    NSArray *rules=@[@[@"bg",@"background|pattern|배경|패턴"],@[@"frame",@"frame|border|프레임|테두리"],@[@"deco",@"deco|ornament|object|소품|장식|데코"],@[@"main",@"person|people|human|animal|character|santa|bear|cat|dog|rabbit|reindeer|nutcracker|사람|인물|동물|캐릭터|산타|곰|토끼"]];
    for(NSArray *rule in rules)if([s rangeOfString:rule[1] options:NSRegularExpressionSearch].location!=NSNotFound){kind=rule[0];break;}
    [groups[kind] addObject:url];
   }
   NSMutableArray *entries=[NSMutableArray array];
   for(NSString *kind in @[@"main",@"deco",@"frame",@"bg",@"other"]){NSMutableArray *a=groups[kind];for(NSUInteger i=a.count;i>1;i--)[a exchangeObjectAtIndex:i-1 withObjectAtIndex:arc4random_uniform((uint32_t)i)];
    NSUInteger limit=[kind isEqual:@"main"]||[kind isEqual:@"deco"]?35:15;
    for(NSURL *url in [a subarrayWithRange:NSMakeRange(0,MIN(limit,a.count))]){@autoreleasepool{
     CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);if(!src)continue;
     NSDictionary *opts=@{(__bridge NSString*)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge NSString*)kCGImageSourceCreateThumbnailWithTransform:@YES,(__bridge NSString*)kCGImageSourceThumbnailMaxPixelSize:@920};
     CGImageRef cg=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);CFRelease(src);if(!cg)continue;
     NSBitmapImageRep *rep=[[NSBitmapImageRep alloc]initWithCGImage:cg];CGImageRelease(cg);NSData *png=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];if(png)[entries addObject:@{@"kind":kind,@"data":[@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]]}];
    }}
   }
   dispatch_async(dispatch_get_main_queue(),^{[self.web callAsyncJavaScript:@"await receiveFolder(entries, folderName); return true;" arguments:@{@"entries":entries,@"folderName":root.lastPathComponent} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id value,NSError *error){if(error){NSAlert *a=[NSAlert new];a.messageText=@"폴더를 읽지 못했습니다.";a.informativeText=error.localizedDescription;[a beginSheetModalForWindow:self.window completionHandler:nil];}}];});
  });
 }];
}

-(void)videoUpdate:(NSString*)text done:(BOOL)done {
 NSData *json=[NSJSONSerialization dataWithJSONObject:@[text,@(done)] options:0 error:nil];NSString *args=[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding];
 dispatch_async(dispatch_get_main_queue(),^{[self.web evaluateJavaScript:[NSString stringWithFormat:@"videoStatus.apply(null,%@)",args] completionHandler:nil];});
}
-(void)makeVideo:(NSDictionary*)cfg{
 NSArray *items=cfg[@"items"];if(![items isKindOfClass:NSArray.class]||!items.count)return;
 NSSavePanel *panel=[NSSavePanel savePanel];panel.allowedContentTypes=@[UTTypeMPEG4Movie];panel.nameFieldStringValue=@"목업 영상.mp4";
 void (^startRender)(NSURL*)=^(NSURL *destination){
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{@autoreleasepool{
   NSInteger width=[cfg[@"width"] integerValue],height=[cfg[@"height"] integerValue],fps=30;
   if(width<100||height<100||width>2000||height>2000){[self videoUpdate:@"영상 크기를 확인해 주세요." done:YES];return;}
   NSMutableArray *pictures=[NSMutableArray array],*blurred=[NSMutableArray array],*durations=[NSMutableArray array];NSInteger frames=0;CIContext *blurContext=[CIContext contextWithOptions:nil];
   for(NSDictionary *s in items){NSString *data=s[@"data"];NSArray *parts=[data componentsSeparatedByString:@","];NSData *bytes=parts.count>1?[[NSData alloc]initWithBase64EncodedString:parts.lastObject options:0]:nil;
    CGImageSourceRef src=bytes?CGImageSourceCreateWithData((__bridge CFDataRef)bytes,NULL):NULL;CGImageRef im=src?CGImageSourceCreateImageAtIndex(src,0,NULL):NULL;if(src)CFRelease(src);
    if(!im){[self videoUpdate:@"이미지를 읽지 못했습니다." done:YES];return;}[pictures addObject:(__bridge id)im];
    if([cfg[@"blur"] boolValue]){CGFloat scale=180.0/MAX(CGImageGetWidth(im),CGImageGetHeight(im));CIImage *small=[[CIImage imageWithCGImage:im] imageByApplyingTransform:CGAffineTransformMakeScale(scale,scale)];CGRect extent=small.extent;CIFilter *filter=[CIFilter filterWithName:@"CIGaussianBlur"];[filter setValue:[small imageByClampingToExtent] forKey:kCIInputImageKey];[filter setValue:@5.5 forKey:kCIInputRadiusKey];CGImageRef blurry=[blurContext createCGImage:filter.outputImage fromRect:extent];if(blurry){[blurred addObject:(__bridge id)blurry];CGImageRelease(blurry);}else [blurred addObject:(__bridge id)im];}else [blurred addObject:(__bridge id)im];CGImageRelease(im);
    NSInteger count=MAX(15,MIN(1800,lround([s[@"duration"] doubleValue]*fps)));[durations addObject:@(count)];frames+=count;
   }
   NSString *uid=NSUUID.UUID.UUIDString;NSURL *silent=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[uid stringByAppendingString:@"-silent.mp4"]]];NSURL *final=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[uid stringByAppendingString:@"-final.mp4"]]];
   NSError *error=nil;AVAssetWriter *writer=[[AVAssetWriter alloc]initWithURL:silent fileType:AVFileTypeMPEG4 error:&error];
   NSDictionary *videoSettings=@{AVVideoCodecKey:AVVideoCodecTypeH264,AVVideoWidthKey:@(width),AVVideoHeightKey:@(height),AVVideoCompressionPropertiesKey:@{AVVideoAverageBitRateKey:@(5000000)}};
   AVAssetWriterInput *input=[AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];input.expectsMediaDataInRealTime=NO;
   NSDictionary *attrs=@{(id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32ARGB),(id)kCVPixelBufferWidthKey:@(width),(id)kCVPixelBufferHeightKey:@(height)};
   AVAssetWriterInputPixelBufferAdaptor *adaptor=[AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:attrs];
   if(!writer||![writer canAddInput:input]){[self videoUpdate:@"영상 저장을 시작하지 못했습니다." done:YES];return;}[writer addInput:input];if(![writer startWriting]){[self videoUpdate:writer.error.localizedDescription?:@"영상을 만들 수 없습니다." done:YES];return;}[writer startSessionAtSourceTime:kCMTimeZero];
   CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();BOOL ok=YES;NSInteger current=0,start=0,index=0;double fade=MAX(0,MIN(3,[cfg[@"fade"] doubleValue]));
   for(NSInteger f=0;f<frames&&ok;f++){@autoreleasepool{
    while(index+1<items.count&&f>=start+[durations[index] integerValue]){start+=[durations[index] integerValue];index++;}
    while(!input.readyForMoreMediaData&&writer.status==AVAssetWriterStatusWriting)[NSThread sleepForTimeInterval:.005];if(writer.status!=AVAssetWriterStatusWriting){ok=NO;break;}
    CVPixelBufferRef buf=NULL;if(CVPixelBufferPoolCreatePixelBuffer(NULL,adaptor.pixelBufferPool,&buf)!=kCVReturnSuccess){ok=NO;break;}
    CVPixelBufferLockBaseAddress(buf,0);CGContextRef ctx=CGBitmapContextCreate(CVPixelBufferGetBaseAddress(buf),width,height,8,CVPixelBufferGetBytesPerRow(buf),cs,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Big);
    CGContextSetRGBFillColor(ctx,.09,.08,.1,1);CGContextFillRect(ctx,CGRectMake(0,0,width,height));
    void (^draw)(NSInteger,double,double)=^(NSInteger ix,double t,double alpha){CGImageRef img=(__bridge CGImageRef)pictures[ix];double iw=CGImageGetWidth(img),ih=CGImageGetHeight(img),dur=[durations[ix] doubleValue]/fps,p=MAX(0,MIN(1,t/dur));NSString *fx=items[ix][@"effect"];if([fx isEqual:@"mix"])fx=@[@"in",@"out",@"slide"][ix%3];
     NSString *fit=items[ix][@"fit"];if(!fit||[fit isEqual:@"global"])fit=cfg[@"fit"];double base=[fit isEqual:@"contain"]?MIN(width/iw,height/ih):MAX(width/iw,height/ih);BOOL cover=![fit isEqual:@"contain"];double zoom=[fx isEqual:@"in"]?1+.12*p:[fx isEqual:@"out"]?1.12-.12*p:[fx isEqual:@"slide"]?1.12:1;double ww=iw*base*zoom,hh=ih*base*zoom,dx=[fx isEqual:@"slide"]?(p-.5)*MIN(width*.08,MAX(0,ww-width)):0;
     CGContextSaveGState(ctx);CGContextSetAlpha(ctx,alpha);CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);if(!cover&&[cfg[@"blur"] boolValue]){CGImageRef bg=(__bridge CGImageRef)blurred[ix];double bw=CGImageGetWidth(bg),bh=CGImageGetHeight(bg),bs=MAX(width/bw,height/bh)*1.03;CGContextDrawImage(ctx,CGRectMake((width-bw*bs)/2,(height-bh*bs)/2,bw*bs,bh*bs),bg);}CGContextDrawImage(ctx,CGRectMake((width-ww)/2+dx,(height-hh)/2,ww,hh),img);CGContextRestoreGState(ctx);
    };
    double t=(double)(f-start)/fps,actualFade=index&&[cfg[@"transition"] isEqual:@"fade"]?MIN(fade,MIN([durations[index] doubleValue]/fps,[durations[index-1] doubleValue]/fps)):0;
    if(actualFade>0&&t<actualFade){draw(index-1,[durations[index-1] doubleValue]/fps-actualFade+t,1);draw(index,t,t/actualFade);}else draw(index,t,1);
    NSString *first=index==0?cfg[@"opening"]:@"",*last=index==items.count-1?cfg[@"closing"]:@"";NSString *title=first.length&&last.length?[NSString stringWithFormat:@"%@\n%@",first,last]:first.length?first:last;
    if([title isKindOfClass:NSString.class]&&title.length){NSGraphicsContext *gc=[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];[NSGraphicsContext saveGraphicsState];NSGraphicsContext.currentContext=gc;NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.alignment=NSTextAlignmentCenter;NSShadow *shadow=[NSShadow new];shadow.shadowColor=[NSColor colorWithWhite:0 alpha:.75];shadow.shadowBlurRadius=8;shadow.shadowOffset=NSMakeSize(0,-2);NSDictionary *font=@{NSFontAttributeName:[NSFont fontWithName:@"Georgia-Italic" size:width*.075]?:[NSFont systemFontOfSize:width*.075],NSForegroundColorAttributeName:NSColor.whiteColor,NSParagraphStyleAttributeName:style,NSShadowAttributeName:shadow};[title drawInRect:NSMakeRect(width*.08,height*.12,width*.84,height*.18) withAttributes:font];[NSGraphicsContext restoreGraphicsState];}
    CGContextRelease(ctx);CVPixelBufferUnlockBaseAddress(buf,0);ok=[adaptor appendPixelBuffer:buf withPresentationTime:CMTimeMake(f,(int32_t)fps)];CVPixelBufferRelease(buf);current++;
    if(f%30==0)[self videoUpdate:[NSString stringWithFormat:@"영상을 만드는 중… %ld%%",(long)(f*85/frames)] done:NO];
   }}
   CGColorSpaceRelease(cs);if(!ok){[writer cancelWriting];[NSFileManager.defaultManager removeItemAtURL:silent error:nil];[self videoUpdate:writer.error.localizedDescription?:@"영상 생성이 중단되었습니다." done:YES];return;}
   [input markAsFinished];dispatch_semaphore_t wait=dispatch_semaphore_create(0);[writer finishWritingWithCompletionHandler:^{dispatch_semaphore_signal(wait);}];dispatch_semaphore_wait(wait,DISPATCH_TIME_FOREVER);
   if(writer.status!=AVAssetWriterStatusCompleted){[self videoUpdate:writer.error.localizedDescription?:@"영상을 저장하지 못했습니다." done:YES];return;}
   NSDictionary *sound=cfg[@"audio"];NSURL *ready=silent,*audioURL=nil;
   if([sound isKindOfClass:NSDictionary.class]){NSString *raw=sound[@"data"];NSArray *parts=[raw componentsSeparatedByString:@","];NSData *bytes=parts.count>1?[[NSData alloc]initWithBase64EncodedString:parts.lastObject options:0]:nil;
    if(bytes.length){NSString *ext=[sound[@"name"] pathExtension];if(!ext.length)ext=@"m4a";audioURL=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[uid stringByAppendingPathExtension:ext]]];if(![bytes writeToURL:audioURL options:NSDataWritingAtomic error:&error]){[self videoUpdate:@"음악 파일을 준비하지 못했습니다." done:YES];return;}
     AVURLAsset *v=[AVURLAsset URLAssetWithURL:silent options:nil],*a=[AVURLAsset URLAssetWithURL:audioURL options:nil];AVAssetTrack *vt=[[v tracksWithMediaType:AVMediaTypeVideo] firstObject],*at=[[a tracksWithMediaType:AVMediaTypeAudio] firstObject];
     if(!at||!vt){[self videoUpdate:@"음악 파일을 읽을 수 없습니다. 다른 파일을 선택해 주세요." done:YES];[NSFileManager.defaultManager removeItemAtURL:audioURL error:nil];[NSFileManager.defaultManager removeItemAtURL:silent error:nil];return;}
     AVMutableComposition *mix=[AVMutableComposition composition];AVMutableCompositionTrack *mv=[mix addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];[mv insertTimeRange:CMTimeRangeMake(kCMTimeZero,v.duration) ofTrack:vt atTime:kCMTimeZero error:&error];
     AVMutableCompositionTrack *ma=[mix addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid];CMTime length=CMTimeMinimum(a.duration,v.duration);if(CMTIME_COMPARE_INLINE(length,>,kCMTimeZero))[ma insertTimeRange:CMTimeRangeMake(kCMTimeZero,length) ofTrack:at atTime:kCMTimeZero error:&error];
     AVAssetExportSession *exporter=[[AVAssetExportSession alloc]initWithAsset:mix presetName:AVAssetExportPresetHighestQuality];exporter.outputURL=final;exporter.outputFileType=AVFileTypeMPEG4;dispatch_semaphore_t done=dispatch_semaphore_create(0);[self videoUpdate:@"음악을 합치는 중…" done:NO];[exporter exportAsynchronouslyWithCompletionHandler:^{dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);
     if(exporter.status!=AVAssetExportSessionStatusCompleted){[self videoUpdate:exporter.error.localizedDescription?:@"음악을 합치지 못했습니다." done:YES];[NSFileManager.defaultManager removeItemAtURL:audioURL error:nil];[NSFileManager.defaultManager removeItemAtURL:silent error:nil];return;}ready=final;
    }
   }
   NSData *video=[NSData dataWithContentsOfURL:ready options:NSDataReadingMappedIfSafe error:&error];if(video&&[video writeToURL:destination options:NSDataWritingAtomic error:&error]){[self videoUpdate:@"영상 저장 완료" done:YES];if(self.testing){NSLog(@"VIDEO_OK %lu bytes",video.length);exit(0);}}else [self videoUpdate:error.localizedDescription?:@"영상 저장에 실패했습니다." done:YES];
   [NSFileManager.defaultManager removeItemAtURL:silent error:nil];[NSFileManager.defaultManager removeItemAtURL:final error:nil];if(audioURL)[NSFileManager.defaultManager removeItemAtURL:audioURL error:nil];
  }});
 };
 if(self.testing){startRender([NSURL fileURLWithPath:@"/private/tmp/pink-video-test.mp4"]);return;}
 [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse choice){if(choice==NSModalResponseOK)startRender(panel.URL);else [self videoUpdate:@"저장이 취소되었습니다." done:YES];}];
}

-(void)userContentController:(WKUserContentController*)c didReceiveScriptMessage:(WKScriptMessage*)msg{
 if(!msg.frameInfo.mainFrame||!msg.frameInfo.request.URL.fileURL)return;
 if([msg.name isEqualToString:@"video"]){[self makeVideo:msg.body];return;}
 if([msg.name isEqualToString:@"folder"]){[self chooseFolder];return;}
 NSData *data=[[NSData alloc]initWithBase64EncodedString:msg.body[@"data"] options:0];
 NSString *name=msg.body[@"name"];
 if(!data.length||![NSBitmapImageRep imageRepWithData:data])return;
 if(_testing){NSLog(@"%@ %lu bytes",name,data.length);if([name containsString:@"14"])exit(0);return;}
 NSSavePanel *p=[NSSavePanel savePanel];p.allowedContentTypes=@[UTTypePNG];p.nameFieldStringValue=name;
 [p beginSheetModalForWindow:_window completionHandler:^(NSModalResponse r){
 if(r==NSModalResponseOK){NSError *error=nil;if(![data writeToURL:p.URL options:NSDataWritingAtomic error:&error])[NSApp presentError:error];}
 }];
}
-(void)webView:(WKWebView*)w didFinishNavigation:(WKNavigation*)nav{
 if(!_testing)return;
 [w evaluateJavaScript:@"void(async()=>{         for(let i=0;i<150 && !document.querySelector('#status').textContent.includes('완료');i++)await new Promise(r=>setTimeout(r,100));         if(!document.querySelector('#status').textContent.includes('완료'))throw Error('loading');         document.querySelector('#flat').click();         for(const id of ['dieCard','ornament','product4','product5','product6','product7','product8','card','product10','box','product12','product13','product14']){           document.getElementById(id).click();           const c=document.querySelector('#mock');           if(!c.width||!c.getContext('2d').getImageData(c.width/2,c.height/2,1,1).data[3])throw Error(id)         }         document.querySelector('#save').click();         })()" completionHandler:^(id result,NSError*e){if(e){NSLog(@"%@",e);exit(3);}}];
}
@end
int main(int argc,const char **argv){@autoreleasepool{
 Studio *delegate=[Studio new];delegate.testing=argc>1&&!strcmp(argv[1],"--check-studio");
 [NSApplication sharedApplication];[NSApp setActivationPolicy:delegate.testing?NSApplicationActivationPolicyAccessory:NSApplicationActivationPolicyRegular];
 NSApp.delegate=delegate;[NSApp run];}return 0;}
