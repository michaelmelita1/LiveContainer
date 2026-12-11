//
//  main.m
//  LiveContainer
//
//  Created by Duy Tran on 30/8/26.
//
@import Foundation;
#import <CommonCrypto/CommonCrypto.h>
#import "../LiveContainer/FoundationPrivate.h"
//#import "../LiveContainer/UIKitPrivate.h"
#import "../LiveContainer/utils.h"

@interface LiveProcessHandler : NSObject<NSExtensionRequestHandling>
+ (NSExtensionContext *)extensionContext;
+ (NSDictionary *)retrievedAppInfo;
@end

@interface StikJITWrapper : NSObject
+ (NSString *)enableJITWith:(int)pid timeout:(NSTimeInterval)timeout pairingFile:(NSURL *)pairing ddiPath:(NSURL *)ddi scriptJs:(NSString *)script;
@end

static int StikJITExitWithError(NSString *error) {
    NSLog(@"Cancelling with error: %@", error);
    NSExtensionContext *context = [NSClassFromString(@"LiveProcessHandler") extensionContext];
    [context cancelRequestWithError:[NSError errorWithDomain:@"StikJIT" code:1 userInfo:@{NSLocalizedDescriptionKey: error}]];
    return 1;
}

int StikJITHeadlessMain(void) {
    NSError *e;
    NSDictionary *appInfo = [NSClassFromString(@"LiveProcessHandler") retrievedAppInfo];
    NSString *sandboxExtension = appInfo[@"sandboxExtension"];
    NSArray *sandboxExtensionSplit = [sandboxExtension componentsSeparatedByString:@";"];
    if (sandbox_extension_consume(sandboxExtension.UTF8String) < 1) {
        return StikJITExitWithError(@"Failed in sandbox_extension_issue_file");
    }
    
    NSString *path = sandboxExtensionSplit.lastObject;
    NSURL *sandboxURL = [NSURL fileURLWithPath:path];
    if (!sandboxURL) {
        return StikJITExitWithError(e.localizedDescription);
    }
    
    // LiveContainer's own copy first, then SideStore's. SideStore moves ALTPairingFile.mobiledevicepairing to
    // PairingFile_*.plist on launch and deletes it.
    NSURL *pairingFile = [sandboxURL URLByAppendingPathComponent:@"LCPairingFile.mobiledevicepairing"];
    NSURL *legacyPairingFile = [sandboxURL URLByAppendingPathComponent:@"ALTPairingFile.mobiledevicepairing"];
    if (![NSFileManager.defaultManager fileExistsAtPath:pairingFile.path] && [NSFileManager.defaultManager fileExistsAtPath:legacyPairingFile.path]) {
        [NSFileManager.defaultManager copyItemAtURL:legacyPairingFile toURL:pairingFile error:nil];
    }
    for (NSString *name in @[@"ALTPairingFile.mobiledevicepairing", @"PairingFile_Lockdown.plist", @"PairingFile_RemoteRP.plist"]) {
        if ([NSFileManager.defaultManager fileExistsAtPath:pairingFile.path]) break;
        pairingFile = [sandboxURL URLByAppendingPathComponent:name];
    }
    NSURL *ddiPath = [sandboxURL URLByAppendingPathComponent:@"DMG"];
    if (![NSFileManager.defaultManager fileExistsAtPath:pairingFile.path]) {
        return StikJITExitWithError(@"Pairing file is not set.");
    }
    
    pid_t pid = [appInfo[@"pid"] unsignedIntValue];
    NSString *scriptJs = appInfo[@"script"];
    NSString *error = [StikJITWrapper enableJITWith:pid timeout:0.2 pairingFile:pairingFile ddiPath:ddiPath scriptJs:scriptJs];
    if (error.length < 1) return 0;
    if ([error containsString:@"Timed out connecting to"]) {
        error = [error stringByAppendingString:@"\n\nIs LocalDevVPN connected?"];
        // FIXME: auto open URL does not work
        // NSString *callbackScheme = appInfo[@"callbackScheme"];
        // LSApplicationWorkspace* workspace = [PrivClass(LSApplicationWorkspace) defaultWorkspace];
        // [workspace openURL:[NSURL fileURLWithPath:[@"localdevvpn://enable?scheme=" stringByAppendingString:callbackScheme]]];
        // error = [StikJITWrapper enableJITWith:pid timeout:4 pairingFile:pairingFile ddiPath:ddiPath scriptJs:scriptJs];
    }
    return StikJITExitWithError(error);
}
