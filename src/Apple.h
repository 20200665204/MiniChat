// Minimal iOS arm64 interface declarations for cross-compiling on Windows.
// The implementations are supplied by iOS. Xcode builds use Apple's headers.
#if __has_include(<UIKit/UIKit.h>)
#import <UIKit/UIKit.h>
#else
typedef _Bool BOOL;
typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef double CGFloat;
typedef struct CGPoint {CGFloat x,y;} CGPoint;
typedef struct CGSize {CGFloat width,height;} CGSize;
typedef struct CGRect {CGPoint origin;CGSize size;} CGRect;
typedef struct UIEdgeInsets {CGFloat top,left,bottom,right;} UIEdgeInsets;
#define YES 1
#define NO 0
#define nil ((id)0)
#define UIControlStateNormal 0
#define UIKeyboardLayoutGuide id
#define NSLayoutAttributeTop 3
#define NSLayoutAttributeBottom 4
#define UIAlertControllerStyleAlert 1
#define UIAlertActionStyleDefault 0
#define UIAlertActionStyleCancel 1
#define UIViewAutoresizingFlexibleWidth 2
#define UIViewAutoresizingFlexibleHeight 16
#define NSTextAlignmentCenter 1
@class NSString, NSArray, UIView, UIWindow, UIViewController, UIColor, UIFont, UIAlertAction, NSNotification, NSNotificationCenter, NSUserDefaults, NSURL, NSBundle, UIKeyCommand, NSLayoutConstraint, UILayoutGuide, UITapGestureRecognizer, NSTimer, UIApplication;
typedef void (^Action)(UIAlertAction *);
__attribute__((objc_root_class))
@interface NSObject
+ (instancetype)new;
+ (instancetype)alloc;
+ (Class)class;
- (Class)class;
- (instancetype)init;
- (BOOL)respondsToSelector:(SEL)s;
- (BOOL)isKindOfClass:(Class)cls;
- (BOOL)isEqual:(id)x;
- (void)performSelector:(SEL)s withObject:(id)obj afterDelay:(double)t;
@end
@interface NSString : NSObject
+ (instancetype)stringWithFormat:(NSString *)fmt,...;
@property(readonly) NSUInteger length;
@property(readonly) NSString *lowercaseString;
- (BOOL)isEqualToString:(NSString*)s;
- (BOOL)hasPrefix:(NSString*)s;
- (BOOL)hasSuffix:(NSString*)s;
@end
@interface NSArray : NSObject
@property(readonly) NSUInteger count;
- (id)objectAtIndex:(NSUInteger)n;
@end
@interface NSDictionary : NSObject
+ (instancetype)dictionary;
- (id)objectForKey:(id)k;
@end
@interface NSBundle : NSObject
+ (instancetype)mainBundle;
- (id)objectForInfoDictionaryKey:(NSString*)key;
@end
@interface NSURL : NSObject
+ (instancetype)URLWithString:(NSString*)url;
@property(readonly) NSString *host, *scheme;
@end
@interface NSUserDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (void)setObject:(id)o forKey:(NSString*)k;
- (void)setBool:(BOOL)b forKey:(NSString*)k;
- (BOOL)boolForKey:(NSString*)k;
@end
@interface NSNotificationCenter : NSObject
+ (instancetype)defaultCenter;
- (void)addObserver:(id)obj selector:(SEL)s name:(NSString*)name object:(id)source;
@end
@interface NSTimer : NSObject
+ (instancetype)scheduledTimerWithTimeInterval:(double)t target:(id)o selector:(SEL)s userInfo:(id)arg repeats:(BOOL)r;
- (void)invalidate;
@end
@interface UIApplication : NSObject
+ (instancetype)sharedApplication;
@property(readonly) NSArray *windows;
- (BOOL)sendAction:(SEL)act to:(id)target from:(id)sender forEvent:(id)event;
- (void)openURL:(NSURL*)u options:(id)opts completionHandler:(void(^)(BOOL ok))block;
@end
@interface UIColor : NSObject
+ (instancetype)systemBackgroundColor;
+ (instancetype)labelColor;
@end
@interface UIFont : NSObject
+ (instancetype)boldSystemFontOfSize:(double)size;
@end
@interface NSLayoutConstraint : NSObject
@property(readonly) id firstItem, secondItem;
@property(readonly) NSInteger firstAttribute,secondAttribute;
@property(readonly) float priority;
@property double constant;
@end
@interface UILayoutGuide : NSObject
@property(readonly) CGRect layoutFrame;
@end
@interface UIView : NSObject
- (instancetype)initWithFrame:(CGRect)frame;
@property(readonly) NSArray *subviews,*constraints;
@property(readonly) UIView *superview;
@property(readonly) UILayoutGuide *keyboardLayoutGuide;
@property(readonly) UIEdgeInsets safeAreaInsets;
@property(readonly) UIWindow *window;
@property CGRect bounds,frame;
@property BOOL hidden,userInteractionEnabled;
@property CGFloat alpha;
@property NSUInteger autoresizingMask;
@property(strong) UIColor *backgroundColor;
- (void)addGestureRecognizer:(id)gr;
- (void)addSubview:(UIView*)v;
- (void)removeFromSuperview;
- (BOOL)endEditing:(BOOL)force;
- (BOOL)isFirstResponder;
- (void)layoutIfNeeded;
- (CGRect)convertRect:(CGRect)rect fromView:(UIView*)view;
@end
@interface UILabel : UIView
@property(copy) NSString *text;
@property(strong) UIFont *font;
@property(strong) UIColor *textColor;
@property NSInteger textAlignment,numberOfLines;
@end
@interface UITextField : UIView
@property(copy) NSString *text;
@end
@interface UIWindow : UIView
@property(readonly) UIViewController *rootViewController;
@property(readonly) BOOL isKeyWindow;
@end
@interface UIViewController : NSObject
@property(readonly) NSArray *childViewControllers;
@property(readonly) UIViewController *presentedViewController;
@property(readonly) UIView *view;
- (void)presentViewController:(UIViewController*)vc animated:(BOOL)animated completion:(void(^)(void))block;
@end
@interface UIKeyCommand : NSObject
+ (instancetype)keyCommandWithInput:(NSString*)input modifierFlags:(NSUInteger)f action:(SEL)a;
@end
@interface UITapGestureRecognizer : NSObject
- (instancetype)initWithTarget:(id)o action:(SEL)s;
@property NSUInteger numberOfTapsRequired,numberOfTouchesRequired;
@property BOOL cancelsTouchesInView;
@property(weak) id delegate;
@end
@interface UIAlertAction : NSObject
+ (instancetype)actionWithTitle:(NSString*)title style:(NSInteger)style handler:(Action)block;
@end
@interface UIAlertController : UIViewController
+ (instancetype)alertControllerWithTitle:(NSString*)title message:(NSString*)msg preferredStyle:(NSInteger)style;
- (void)addAction:(UIAlertAction*)action;
@end
extern NSString *NSStringFromClass(Class cls);
extern Class NSClassFromString(NSString *name);
extern SEL NSSelectorFromString(NSString *str);
extern NSString *const UIApplicationDidFinishLaunchingNotification;
extern NSString *const UIApplicationDidBecomeActiveNotification;
extern NSString *const UIApplicationWillResignActiveNotification;
#endif
