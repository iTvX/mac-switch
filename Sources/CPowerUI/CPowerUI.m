#import "CPowerUI.h"

#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static NSString *const MSChargeLimitErrorDomain = @"com.maxyu.macswitch.charge-limit";
static const char *const kPowerUIPath = "/System/Library/PrivateFrameworks/PowerUI.framework/Versions/A/PowerUI";

// Type encodings checked on macOS 27. A selector whose encoding differs is not called.
static const char *const kInitEncoding = "@24@0:8@16";          // initWithClientName:
static const char *const kBoolEncoding = "B16@0:8";             // isMCLSupported
static const char *const kUCharErrorEncoding = "C24@0:8^@16";   // getMCLLimitWithError:
static const char *const kULongErrorEncoding = "Q24@0:8^@16";   // isMCLCurrentlyEnabled:
static const char *const kBoolErrorEncoding = "B24@0:8^@16";    // enableMCL: / disableMCL:

typedef id (*MSInitFunction)(id, SEL, id);
typedef BOOL (*MSBoolFunction)(id, SEL);
typedef unsigned char (*MSUCharErrorFunction)(id, SEL, NSError *__autoreleasing *);
typedef unsigned long long (*MSULongErrorFunction)(id, SEL, NSError *__autoreleasing *);
typedef BOOL (*MSBoolErrorFunction)(id, SEL, NSError *__autoreleasing *);

static BOOL MSHasMethod(Class cls, const char *selector, const char *encoding) {
    Method method = class_getInstanceMethod(cls, sel_registerName(selector));
    if (method == NULL) { return NO; }
    const char *actual = method_getTypeEncoding(method);
    return actual != NULL && strcmp(actual, encoding) == 0;
}

static NSError *MSChargeLimitError(NSString *message) {
    return [NSError errorWithDomain:MSChargeLimitErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

@implementation MSChargeLimitClient {
    id _client;
    BOOL _readsOptimizedCharging;
}

+ (nullable instancetype)clientNamed:(NSString *)name {
    @try {
        if (dlopen(kPowerUIPath, RTLD_NOW) == NULL) { return nil; }
        Class cls = NSClassFromString(@"PowerUISmartChargeClient");
        if (cls == Nil) { return nil; }
        if (!MSHasMethod(cls, "initWithClientName:", kInitEncoding) ||
            !MSHasMethod(cls, "isMCLSupported", kBoolEncoding) ||
            !MSHasMethod(cls, "getMCLLimitWithError:", kUCharErrorEncoding) ||
            !MSHasMethod(cls, "isMCLCurrentlyEnabled:", kULongErrorEncoding) ||
            !MSHasMethod(cls, "enableMCL:", kBoolErrorEncoding) ||
            !MSHasMethod(cls, "disableMCL:", kBoolErrorEncoding)) {
            return nil;
        }
        id instance = ((MSInitFunction)objc_msgSend)([cls alloc], sel_registerName("initWithClientName:"), name);
        if (instance == nil) { return nil; }
        MSChargeLimitClient *wrapper = [[MSChargeLimitClient alloc] initPrivate];
        wrapper->_client = instance;
        wrapper->_readsOptimizedCharging =
            MSHasMethod(cls, "isSmartChargingCurrentlyEnabled:", kULongErrorEncoding);
        return wrapper;
    } @catch (NSException *exception) {
        return nil;
    }
}

- (instancetype)initPrivate {
    return [super init];
}

- (BOOL)isChargeLimitSupported {
    @try {
        return ((MSBoolFunction)objc_msgSend)(_client, sel_registerName("isMCLSupported"));
    } @catch (NSException *exception) {
        return NO;
    }
}

- (BOOL)readLimit:(NSInteger *)limit enabled:(BOOL *)enabled error:(NSError **)error {
    @try {
        NSError *failure = nil;
        unsigned char value = ((MSUCharErrorFunction)objc_msgSend)(
            _client, sel_registerName("getMCLLimitWithError:"), &failure);
        if (failure != nil) {
            if (error != NULL) { *error = failure; }
            return NO;
        }
        failure = nil;
        unsigned long long on = ((MSULongErrorFunction)objc_msgSend)(
            _client, sel_registerName("isMCLCurrentlyEnabled:"), &failure);
        if (failure != nil) {
            if (error != NULL) { *error = failure; }
            return NO;
        }
        *limit = (NSInteger)value;
        *enabled = on != 0;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) { *error = MSChargeLimitError(@"macOS could not report the charge limit."); }
        return NO;
    }
}

- (BOOL)call:(const char *)selector fallback:(NSString *)fallback error:(NSError **)error {
    @try {
        NSError *failure = nil;
        BOOL ok = ((MSBoolErrorFunction)objc_msgSend)(_client, sel_registerName(selector), &failure);
        if (ok && failure == nil) { return YES; }
        if (error != NULL) { *error = failure ?: MSChargeLimitError(fallback); }
        return NO;
    } @catch (NSException *exception) {
        if (error != NULL) { *error = MSChargeLimitError(fallback); }
        return NO;
    }
}

- (BOOL)enableLimit:(NSError **)error {
    return [self call:"enableMCL:" fallback:@"macOS could not turn on the charge limit." error:error];
}

- (BOOL)disableLimit:(NSError **)error {
    return [self call:"disableMCL:" fallback:@"macOS could not turn off the charge limit." error:error];
}

- (NSInteger)optimizedChargingState {
    if (!_readsOptimizedCharging) { return -1; }
    @try {
        NSError *failure = nil;
        unsigned long long on = ((MSULongErrorFunction)objc_msgSend)(
            _client, sel_registerName("isSmartChargingCurrentlyEnabled:"), &failure);
        return failure != nil ? -1 : (on != 0 ? 1 : 0);
    } @catch (NSException *exception) {
        return -1;
    }
}

@end
