#import <Foundation/Foundation.h>
/// Runs a block and returns the reason if it raised an Objective-C exception, which Swift can't catch.
NSString *_Nullable BoloTry(void (NS_NOESCAPE ^_Nonnull block)(void));
