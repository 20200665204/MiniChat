// SPDX-License-Identifier: GPL-3.0-or-later
#import "Apple.h"

// Integrates with the open-source Reynard 0.26 key commands. No page scripts,
// credential handling, proxy, WebKit fallback or custom network endpoints.
static NSString *const Home = @"https://chatgpt.com/";
static NSString *const Manual = @"MiniChat.showTools";
static NSString *const NewTab = @"newTabKeyCommand:";
static NSString *const Cleanup = @"closeOtherTabsKeyCommand:";

static UIView *findView(UIView *parent, NSString *name, int depth) {
    if (!parent || !depth) return nil;
    if ([parent isKindOfClass:NSClassFromString(name)]) return parent;
    NSArray *children = parent.subviews;
    for (NSUInteger i=0;i<children.count;i++) {
        UIView *v = findView([children objectAtIndex:i], name, depth-1);
        if (v) return v;
    }
    return nil;
}

static UIViewController *browser(UIViewController *vc) {
    if (!vc) return nil;
    NSArray *children = vc.childViewControllers;
    for (NSUInteger i=children.count;i>0;i--) {
        UIViewController *match=browser([children objectAtIndex:i-1]);
        if (match) return match;
    }
    if (![vc respondsToSelector:NSSelectorFromString(NewTab)]) return nil;
    return findView(vc.view,@"Reynard.BrowserChrome",2) ? vc : nil;
}

static BOOL isChat(NSString *text) {
    NSURL *u=[NSURL URLWithString:text ?: @""];
    return [u.scheme.lowercaseString isEqualToString:@"https"]
        && [u.host.lowercaseString isEqualToString:@"chatgpt.com"];
}

static void configure(void) {
    NSUserDefaults *p=NSUserDefaults.standardUserDefaults;
    [p setObject:Home forKey:@"default.NewTabSettings.customNewTabURL"];
    [p setObject:@"customURL" forKey:@"default.NewTabSettings.newTabDisplayOption"];
    [p setObject:@"lastTab" forKey:@"default.HomepageSettings.openingScreen"];
    [p setBool:NO forKey:@"default.AppearanceSettings.scrollToHideToolbarEnabled"];
    [p setBool:NO forKey:@"default.AppearanceSettings.showsLandscapeTabBar"];
    [p setBool:YES forKey:@"default.AppearanceSettings.showsFullWebsiteAddress"];
    [p setBool:NO forKey:@"default.HomepageSettings.showsRecommendations"];
    [p setBool:NO forKey:@"default.HomepageSettings.showsNewUpdates"];
}

@interface MiniChatShell : NSObject
@end

@implementation MiniChatShell {
    NSTimer *_timer;
    __weak UIWindow *_window;
    __weak UIViewController *_vc;
    __weak UIView *_chrome;
    __weak UIView *_content;
    __weak UIView *_web;
    __weak UITextField *_address;
    UILabel *_splash;
    NSLayoutConstraint *_top, *_bottom, *_webBottom;
    CGFloat _oldT, _oldB, _oldW;
    int _ticks;
    BOOL _started, _manual, _compact, _needsCleanup, _hasUpdate, _prompted;
}
static MiniChatShell *shell;
+ (void)load {
    shell=[self new];
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:shell selector:@selector(launch:) name:UIApplicationDidFinishLaunchingNotification object:nil];
    [nc addObserver:shell selector:@selector(active:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [nc addObserver:shell selector:@selector(inactive:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:shell selector:@selector(updateFound:) name:@"Settings.AppUpdateAvailable" object:nil];
}
- (void)updateFound:(id)n { _hasUpdate=YES; }
- (void)releases {
    NSURL *url=[NSURL URLWithString:@"https://github.com/20200665204/MiniChat/releases/latest"];
    [UIApplication.sharedApplication openURL:url options:[NSDictionary dictionary] completionHandler:nil];
}
- (void)offerUpdate {
    _prompted=YES;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"MiniChat 有新版本" message:@"前往 TrollStore 确认覆盖安装。请先保存未发送的内容。如未启用 URL Scheme，请从发布页下载。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"打开 TrollStore" style:0 handler:^(UIAlertAction *x){
        NSURL *url=[NSURL URLWithString:@"apple-magnifier://install?url=https://github.com/20200665204/MiniChat/releases/latest/download/MiniChat.tipa"];
        [UIApplication.sharedApplication openURL:url options:[NSDictionary dictionary] completionHandler:^(BOOL ok){ if (!ok) [self releases]; }];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"查看发布页" style:0 handler:^(UIAlertAction *x){ [self releases]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil]];
    [_window.rootViewController presentViewController:a animated:YES completion:nil];
}
- (void)launch:(id)n {
    configure();
    _manual=[NSUserDefaults.standardUserDefaults boolForKey:Manual];
}
- (void)active:(id)n {
    if (_timer) return;
    _timer=[NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [self tick:nil];
}
- (void)inactive:(id)n {
    [_timer invalidate]; _timer=nil;
}
- (BOOL)gestureRecognizer:(id)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(id)other {
    return YES;
}
- (void)performCommand:(NSString*)name {
    SEL action=NSSelectorFromString(name);
    if (![_vc respondsToSelector:action]) return;
    UIKeyCommand *key=[UIKeyCommand keyCommandWithInput:@"t" modifierFlags:(1UL<<20) action:action];
    [UIApplication.sharedApplication sendAction:action to:_vc from:key forEvent:nil];
}
- (void)openHome {
    configure();
    _manual=NO;
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:Manual];
    [_window endEditing:YES];
    _needsCleanup = !_address.text.length || [_address.text isEqualToString:@"about:blank"];
    [self performCommand:NewTab];
}
- (void)attach:(UIWindow*)window controller:(UIViewController*)vc {
    [self restore];
    _window=window; _vc=vc;
    _chrome=findView(vc.view,@"Reynard.BrowserChrome",2);
    _content=findView(vc.view,@"Reynard.ContentView",2);
    _web=findView(_content,@"Reynard.WebContentView",4);
    _address=(UITextField*)findView(_chrome,@"Reynard.AddressBarTextField",18);
    UITapGestureRecognizer *gr=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(menu:)];
    gr.numberOfTouchesRequired=2;
    gr.numberOfTapsRequired=2;
    gr.cancelsTouchesInView=NO;
    gr.delegate=(id)self;
    [window addGestureRecognizer:gr];
    _ticks=0; _started=NO;
    [_splash removeFromSuperview];
    _splash=[[UILabel alloc] initWithFrame:vc.view.bounds];
    _splash.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _splash.backgroundColor=UIColor.systemBackgroundColor;
    _splash.textColor=UIColor.labelColor;
    _splash.textAlignment=NSTextAlignmentCenter;
    _splash.numberOfLines=2;
    _splash.font=[UIFont boldSystemFontOfSize:24];
    _splash.text=@"MiniChat";
    [vc.view addSubview:_splash];
}
- (void)restore {
    if (!_compact) return;
    _compact=NO;
    _top.constant=_oldT; _bottom.constant=_oldB; _webBottom.constant=_oldW;
    _top=nil; _bottom=nil; _webBottom=nil;
    _chrome.alpha=1;
    _chrome.userInteractionEnabled=YES;
}
static CGFloat anchorY(NSLayoutConstraint *c, UIView *root) {
    id item=c.secondItem;
    CGRect r;
    if ([item isKindOfClass:UIView.class]) {
        UIView *v=item;
        r=[root convertRect:v.bounds fromView:v];
    } else if ([item isKindOfClass:UILayoutGuide.class]) {
        r=[(UILayoutGuide*)item layoutFrame];
    } else return 0;
    return r.origin.y+(c.secondAttribute==NSLayoutAttributeBottom?r.size.height:0);
}
static void setOffset(NSLayoutConstraint *c, CGFloat v) {
    if (v-c.constant>0.4 || c.constant-v>0.4) c.constant=v;
}
- (void)layout {
    UIView *root=_vc.view;
    if (!_web || !_content || !_chrome || !root.window) { [self restore]; return; }
    NSArray *cs=root.constraints;
    NSLayoutConstraint *top=nil,*bottom=nil,*webBottom=nil;
    for (NSUInteger i=0;i<cs.count;i++) {
        NSLayoutConstraint *c=[cs objectAtIndex:i];
        if (c.priority<999) continue;
        if (c.firstItem==_content && c.firstAttribute==NSLayoutAttributeTop) top=c;
        if (c.firstItem==_content && c.firstAttribute==NSLayoutAttributeBottom) bottom=c;
        if (c.firstItem==_web && c.firstAttribute==NSLayoutAttributeBottom && c.secondItem==root) webBottom=c;
    }
    if (!top || !bottom || !webBottom || (top.secondItem==root && bottom.secondItem==root)) {
        [self restore]; return;
    }
    if (top!=_top || bottom!=_bottom || webBottom!=_webBottom) {
        [self restore];
        _top=top; _bottom=bottom; _webBottom=webBottom;
        _oldT=top.constant; _oldB=bottom.constant; _oldW=webBottom.constant;
        _compact=YES;
    }
    _chrome.alpha=0; _chrome.userInteractionEnabled=NO;
    UIEdgeInsets safe=root.safeAreaInsets;
    CGFloat h=root.bounds.size.height, end=h-safe.bottom;
    CGRect kb=root.keyboardLayoutGuide.layoutFrame;
    if (kb.size.width>root.bounds.size.width*0.8 && kb.origin.y>safe.top+60 && kb.origin.y<end && kb.origin.y+kb.size.height>=h-2) end=kb.origin.y;
    setOffset(top,safe.top-anchorY(top,root));
    setOffset(bottom,end-anchorY(bottom,root));
    setOffset(webBottom,end-h);
}
- (void)tick:(id)t {
    if (!_vc || !_vc.view.window) {
        NSArray *wins=UIApplication.sharedApplication.windows;
        for (NSUInteger i=0;i<wins.count;i++) {
            UIWindow *w=[wins objectAtIndex:i];
            if (!w.isKeyWindow) continue;
            UIViewController *v=browser(w.rootViewController);
            if (v) { [self attach:w controller:v]; break; }
        }
        if (!_vc) return;
    }
    _ticks++;
    if (!_address) _address=(UITextField *)findView(_chrome,@"Reynard.AddressBarTextField",18);
    NSString *url=_address.text;
    BOOL chat=isChat(url);
    if (!_started && _ticks>=3) {
        _started=YES;
        if (!chat && ![url hasPrefix:@"https://auth.openai.com/"]) [self openHome];
    }
    if (_needsCleanup && chat) {
        _needsCleanup=NO;
        [self performCommand:Cleanup];
    }
    if (chat && !_manual && ![_address isFirstResponder]) [self layout];
    else [self restore];
    if (_splash && (chat || _ticks>=10 || (_ticks>4 && url.length))) {
        [_splash removeFromSuperview]; _splash=nil;
    }
    if (_hasUpdate && !_prompted && _ticks>15 && chat && !_window.rootViewController.presentedViewController && !_vc.presentedViewController) [self offerUpdate];
}
- (void)add:(NSString*)label command:(NSString*)cmd to:(UIAlertController*)a {
    [a addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        [self performSelector:@selector(performCommand:) withObject:cmd afterDelay:0.4];
    }]];
}
- (void)menu:(id)g {
    UIViewController *root=_window.rootViewController;
    if (!root || root.presentedViewController || _vc.presentedViewController) return;
    [_window endEditing:YES];
    NSBundle *bundle=NSBundle.mainBundle;
    NSString *message=[NSString stringWithFormat:@"ChatGPT 网页版 · 非官方客户端\nReynard %@ · 专用版 %@",[bundle objectForInfoDictionaryKey:@"MiniReynardVersion"],[bundle objectForInfoDictionaryKey:@"MiniVersion"]];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"MiniChat" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"打开 ChatGPT 首页" style:0 handler:^(UIAlertAction *x){ [self openHome]; }]];
    [self add:@"返回上一页" command:@"goBackKeyCommand:" to:a];
    [self add:@"刷新当前页面" command:@"reloadPageKeyCommand:" to:a];
    [self add:@"查看下载" command:@"showDownloadsKeyCommand:" to:a];
    [a addAction:[UIAlertAction actionWithTitle:_hasUpdate?@"更新 MiniChat":@"查看最新版本" style:0 handler:^(UIAlertAction *x){
        if (self->_hasUpdate) [self performSelector:@selector(offerUpdate) withObject:nil afterDelay:0.4];
        else [self releases];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:_manual?@"恢复专注模式":@"显示浏览器工具" style:0 handler:^(UIAlertAction *x){
        self->_manual=!self->_manual;
        [NSUserDefaults.standardUserDefaults setBool:self->_manual forKey:Manual];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [root presentViewController:a animated:YES completion:nil];
}
@end
