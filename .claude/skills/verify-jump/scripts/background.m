// loaded into the verification copy of Jump only, so a journey can run while someone uses the
// Mac. Jump believes it is the active app, its windows stay behind every normal window, and
// input arrives over a socket instead of through the shared keyboard and pointer.
//
// AppKit and WebKit still process each event, so focus, hover and menus behave as they do for a
// real user. what is faked is activation itself: use `jumpctl launch --foreground` to prove that.

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <sys/socket.h>
#import <sys/un.h>

static __weak NSWindow *gKey;          // the window Jump believes is key
static NSMutableDictionary *gHotkeys;  // "keycode:modifiers" to the registration behind it
static NSMutableArray *gStatusItems;
static BOOL gPointerPlaced;
static NSPoint gPointer;               // the virtual pointer, in screen coordinates
static __weak NSWindow *gHovered;      // the window that was told the pointer is inside it
static __weak NSWindow *gPressed;      // the window that holds the button during a drag

// ---------------------------------------------------------------------------
// global hotkeys: recorded, never registered with the system
// ---------------------------------------------------------------------------

static NSString *hotkeyName(UInt32 code, UInt32 modifiers) {
  return [NSString stringWithFormat:@"%u:%u", code, modifiers];
}

static OSStatus recordHotkey(UInt32 code, UInt32 modifiers, EventHotKeyID hotkey, EventTargetRef target,
                             OptionBits options, EventHotKeyRef *out) {
  static uintptr_t next = 1;
  uintptr_t ref = next++;
  if (!gHotkeys) gHotkeys = [NSMutableDictionary dictionary];
  gHotkeys[hotkeyName(code, modifiers)] =
      @{@"ref" : @(ref), @"signature" : @(hotkey.signature), @"id" : @(hotkey.id)};
  *out = (EventHotKeyRef)ref;
  return noErr;
}

static OSStatus forgetHotkey(EventHotKeyRef ref) {
  for (NSString *name in gHotkeys.allKeys) {
    if ([gHotkeys[name][@"ref"] unsignedLongValue] == (uintptr_t)ref) [gHotkeys removeObjectForKey:name];
  }
  return noErr;
}

#define INTERPOSE(replacement, original)                                                   \
  __attribute__((used, section("__DATA,__interpose"))) static struct {                     \
    const void *new;                                                                       \
    const void *old;                                                                       \
  } interpose_##original = {(const void *)&replacement, (const void *)&original};
INTERPOSE(recordHotkey, RegisterEventHotKey)
INTERPOSE(forgetHotkey, UnregisterEventHotKey)

static NSString *sendHotkey(NSString *code, NSString *modifiers) {
  NSDictionary *found = gHotkeys[hotkeyName(code.intValue, modifiers.intValue)];
  if (!found) return @"error: Jump has not registered that hotkey";
  EventHotKeyID hotkey = {[found[@"signature"] unsignedIntValue], [found[@"id"] unsignedIntValue]};
  for (NSNumber *kind in @[ @(kEventHotKeyPressed), @(kEventHotKeyReleased) ]) {
    EventRef event;
    CreateEvent(NULL, kEventClassKeyboard, kind.unsignedIntValue, 0, 0, &event);
    SetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, sizeof hotkey, &hotkey);
    SendEventToEventTarget(event, GetApplicationEventTarget());
    ReleaseEvent(event);
  }
  return @"ok";
}

// ---------------------------------------------------------------------------
// pointer
// ---------------------------------------------------------------------------

static NSView *webView(NSView *view) {
  if ([view isKindOfClass:NSClassFromString(@"WKWebView")]) return view;
  for (NSView *child in view.subviews) {
    NSView *found = webView(child);
    if (found) return found;
  }
  return nil;
}

static NSEvent *mouseEvent(NSWindow *window, NSEventType type) {
  NSPoint point = [window convertPointFromScreen:gPointer];
  NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
  if (type == NSEventTypeMouseEntered || type == NSEventTypeMouseExited) {
    return [NSEvent enterExitEventWithType:type location:point modifierFlags:0 timestamp:now
                              windowNumber:window.windowNumber context:nil eventNumber:0
                            trackingNumber:0 userData:NULL];
  }
  BOOL button = type != NSEventTypeMouseMoved;
  return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:now
                        windowNumber:window.windowNumber context:nil eventNumber:0
                          clickCount:button pressure:button];
}

// WebKit listens for movement through its tracking areas, so calling the view does nothing.
static void track(NSWindow *window, NSEventType type) {
  SEL selector = type == NSEventTypeMouseMoved     ? @selector(mouseMoved:)
                 : type == NSEventTypeMouseEntered ? @selector(mouseEntered:)
                                                   : @selector(mouseExited:);
  NSTrackingAreaOptions wanted =
      type == NSEventTypeMouseMoved ? NSTrackingMouseMoved : NSTrackingMouseEnteredAndExited;
  NSEvent *event = mouseEvent(window, type);
  for (NSTrackingArea *area in webView(window.contentView).trackingAreas) {
    if (!(area.options & wanted) || ![area.owner respondsToSelector:selector]) continue;
    ((void (*)(id, SEL, id))objc_msgSend)(area.owner, selector, event);
  }
}

// a window that opens, moves or grows under a resting pointer hears about it from AppKit, with
// no movement by the user. call this after each such change.
static void settlePointer(NSWindow *window) {
  if (!gPointerPlaced || !webView(window.contentView)) return;
  if (window == gKey && window.isVisible && NSPointInRect(gPointer, window.frame)) {
    gHovered = window;
    track(window, NSEventTypeMouseEntered);
  } else if (window == gHovered) {
    gHovered = nil;
    track(window, NSEventTypeMouseExited);
  }
}

// ---------------------------------------------------------------------------
// windows
// ---------------------------------------------------------------------------

static void makeKey(NSWindow *window) {
  NSWindow *previous = gKey;
  if (previous == window) return;
  gKey = window;
  NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
  if (previous) [center postNotificationName:NSWindowDidResignKeyNotification object:previous];
  if (window) [center postNotificationName:NSWindowDidBecomeKeyNotification object:window];
  if (previous) settlePointer(previous);
  if (window) settlePointer(window);
}

// AppKit hands key status to the app's next window when the key window goes away.
static void makeNextKey(NSWindow *leaving) {
  if (gKey != leaving) return;
  for (NSWindow *window in NSApp.windows) {
    if (window != leaving && window.isVisible && webView(window.contentView)) return makeKey(window);
  }
  makeKey(nil);
}

static NSWindow *windowTitled(NSString *title) {
  for (NSWindow *window in NSApp.windows) {
    if (window.isVisible && [window.title isEqual:title]) return window;
  }
  return nil;
}

// ---------------------------------------------------------------------------
// commands
// ---------------------------------------------------------------------------

static NSString *sendKey(NSString *code, NSString *text, NSEventModifierFlags flags) {
  for (NSNumber *type in @[ @(NSEventTypeKeyDown), @(NSEventTypeKeyUp) ]) {
    // looked up each time, because the key press may close the window.
    NSWindow *window = gKey;
    if (!window) return @"ok";
    NSEvent *event = [NSEvent keyEventWithType:type.unsignedIntegerValue location:NSZeroPoint
                                 modifierFlags:flags timestamp:NSProcessInfo.processInfo.systemUptime
                                  windowNumber:window.windowNumber context:nil characters:text
                   charactersIgnoringModifiers:text isARepeat:NO keyCode:code.intValue];
    BOOL down = type.unsignedIntegerValue == NSEventTypeKeyDown;
    if (down && (flags & NSEventModifierFlagCommand) && [NSApp.mainMenu performKeyEquivalent:event]) return @"ok";
    [window sendEvent:event];
  }
  return @"ok";
}

// accessibility measures from the top of the primary display and AppKit from the bottom
static NSPoint screenPoint(NSString *x, NSString *y) {
  return NSMakePoint(x.doubleValue, NSMaxY(NSScreen.screens[0].frame) - y.doubleValue);
}

static NSString *pointAt(NSString *title, NSString *x, NSString *y, BOOL click) {
  NSWindow *window = windowTitled(title);
  if (!window) return @"error: that Jump window is not open";
  NSView *view = webView(window.contentView);
  if (click) makeKey(window);
  gPointer = screenPoint(x, y);
  gPointerPlaced = YES;
  if (gHovered != window) settlePointer(window);
  track(window, NSEventTypeMouseMoved);
  if (!click) return @"ok";
  // sent to the view, because AppKit spends the first click on a background window raising it.
  [view mouseDown:mouseEvent(window, NSEventTypeLeftMouseDown)];
  NSEvent *up = mouseEvent(window, NSEventTypeLeftMouseUp);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
    [view mouseUp:up];
  });
  return @"ok";
}

// AppKit sends every drag step to the window that took the press, even after the pointer leaves it
// or Escape closes it
static NSString *dragStep(NSString *step, NSString *title, NSString *x, NSString *y) {
  BOOL press = [step isEqual:@"press"];
  if (press) {
    NSString *moved = pointAt(title, x, y, NO);
    if (![moved isEqual:@"ok"]) return moved;
    gPressed = windowTitled(title);
    makeKey(gPressed);
  }
  NSWindow *window = gPressed;
  if (!window) return @"error: no drag is in progress";
  gPointer = screenPoint(x, y);
  NSView *view = webView(window.contentView);
  if (press) {
    [view mouseDown:mouseEvent(window, NSEventTypeLeftMouseDown)];
  } else if ([step isEqual:@"drag"]) {
    [view mouseDragged:mouseEvent(window, NSEventTypeLeftMouseDragged)];
  } else {
    gPressed = nil;
    [view mouseUp:mouseEvent(window, NSEventTypeLeftMouseUp)];
    settlePointer(window);
  }
  return @"ok";
}

// runs the item directly, because opening the real menu would capture the user's keyboard.
static NSString *chooseStatusItem(NSString *title) {
  NSMutableArray *titles = [NSMutableArray array];
  for (NSStatusItem *status in gStatusItems) {
    for (NSMenuItem *item in status.menu.itemArray) {
      if (!item.isSeparatorItem) [titles addObject:item.title];
      if (![item.title isEqual:title]) continue;
      if (!item.enabled) return @"error: that menu bar item is disabled";
      [status.menu performActionForItemAtIndex:[status.menu indexOfItem:item]];
      return @"ok";
    }
  }
  return [NSString stringWithFormat:@"error: no menu bar item \"%@\"; found %@", title,
                                    [titles componentsJoinedByString:@", "]];
}

static NSString *run(NSArray<NSString *> *words) {
  NSString *command = words[0];
  NSUInteger count = words.count;
  if ([command isEqual:@"state"]) {
    BOOL active = NSRunningApplication.currentApplication.active;
    return [NSString stringWithFormat:@"%@, key window %@", active ? @"active" : @"inactive", gKey.title ?: @"none"];
  }
  if ([command isEqual:@"hotkey"] && count == 3) return sendHotkey(words[1], words[2]);
  if ([command isEqual:@"tray"] && count == 2) return chooseStatusItem(words[1]);
  if ([command isEqual:@"hover"] && count == 4) return pointAt(words[1], words[2], words[3], NO);
  if ([command isEqual:@"click"] && count == 4) return pointAt(words[1], words[2], words[3], YES);
  if ([@[ @"press", @"drag", @"release" ] containsObject:command] && count == 4) {
    return dragStep(command, words[1], words[2], words[3]);
  }
  if ([command isEqual:@"key"] && count == 4) {
    if (!gKey) return @"error: Jump has no open window, so it cannot take input. run `jumpctl show` first.";
    return sendKey(words[1], words[2], words[3].integerValue);
  }
  return @"error: unknown input command";
}

static void serve(NSString *path) {
  int server = socket(AF_UNIX, SOCK_STREAM, 0);
  struct sockaddr_un address = {.sun_family = AF_UNIX};
  strlcpy(address.sun_path, path.fileSystemRepresentation, sizeof address.sun_path);
  unlink(address.sun_path);
  if (bind(server, (struct sockaddr *)&address, sizeof address) || listen(server, 4)) {
    NSLog(@"verify-jump: could not listen on %@", path);
    return;
  }
  for (;;) {
    int client = accept(server, NULL, NULL);
    if (client < 0) continue;
    char buffer[4096];
    ssize_t length = read(client, buffer, sizeof buffer);
    NSString *line = length > 0 ? [[NSString alloc] initWithBytes:buffer length:length encoding:NSUTF8StringEncoding] : nil;
    if (line) {
      __block NSString *reply;
      dispatch_sync(dispatch_get_main_queue(), ^{
        reply = run([line componentsSeparatedByString:@"\x1f"]);
      });
      const char *bytes = reply.UTF8String;
      write(client, bytes, strlen(bytes));
    }
    close(client);
  }
}

// ---------------------------------------------------------------------------
// setup
// ---------------------------------------------------------------------------

static IMP replace(Class class, SEL selector, id block) {
  Method method = class_getInstanceMethod(class, selector);
  IMP original = method_getImplementation(method);
  IMP replacement = imp_implementationWithBlock(block);
  if (!class_addMethod(class, selector, replacement, method_getTypeEncoding(method))) {
    method_setImplementation(method, replacement);
  }
  return original;
}

__attribute__((constructor)) static void start(void) {
  const char *path = getenv("JUMP_INPUT_SOCKET");
  if (!path) return;
  // editors and other children that Jump starts must not load this.
  unsetenv("DYLD_INSERT_LIBRARIES");
  unsetenv("JUMP_INPUT_SOCKET");
  gStatusItems = [NSMutableArray array];

  Class app = NSApplication.class, window = NSWindow.class;
  replace(app, @selector(activateIgnoringOtherApps:), ^(id self, BOOL force) {});
  replace(app, @selector(activate), ^(id self) {});
  replace(app, @selector(isActive), ^BOOL(id self) { return YES; });
  replace(app, @selector(keyWindow), ^id(id self) { return gKey; });
  replace(window, @selector(isKeyWindow), ^BOOL(id self) { return self == gKey; });
  replace(window, @selector(isMainWindow), ^BOOL(id self) { return self == gKey; });
  replace(window, @selector(makeKeyWindow), ^(id self) { makeKey(self); });
  // WebKit pauses animations in a covered window, which would leave dialogs half closed.
  replace(window, @selector(occlusionState), ^NSWindowOcclusionState(id self) {
    return NSWindowOcclusionStateVisible;
  });

  // the launcher asks to float above every app, so ordering it last is not enough on its own.
  __block IMP setLevel;
  setLevel = replace(window, @selector(setLevel:), ^(NSWindow *self, NSWindowLevel level) {
    NSWindowLevel allowed = webView(self.contentView) ? MIN(level, NSNormalWindowLevel - 1) : level;
    ((void (*)(id, SEL, NSWindowLevel))setLevel)(self, @selector(setLevel:), allowed);
  });
  void (^reveal)(NSWindow *) = ^(NSWindow *self) {
    self.level = NSNormalWindowLevel - 1;
    self.ignoresMouseEvents = YES;  // the user's real pointer passes through
    [self orderWindow:NSWindowBelow relativeTo:0];
  };
  replace(window, @selector(makeKeyAndOrderFront:), ^(NSWindow *self, id sender) {
    reveal(self);
    makeKey(self);
  });
  replace(window, @selector(orderFront:), ^(NSWindow *self, id sender) { reveal(self); });
  replace(window, @selector(orderFrontRegardless), ^(NSWindow *self) { reveal(self); });
  __block IMP orderOut;
  orderOut = replace(window, @selector(orderOut:), ^(NSWindow *self, id sender) {
    ((void (*)(id, SEL, id))orderOut)(self, @selector(orderOut:), sender);
    makeNextKey(self);
    settlePointer(self);
  });
  for (NSNotificationName name in @[ NSWindowDidResizeNotification, NSWindowDidMoveNotification ]) {
    [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { settlePointer(note.object); }];
  }
  [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:nil queue:nil
                                              usingBlock:^(NSNotification *note) { makeNextKey(note.object); }];

  __block IMP makeStatusItem;
  makeStatusItem = replace(NSStatusBar.class, @selector(statusItemWithLength:), ^id(id self, CGFloat length) {
    NSStatusItem *item = ((id(*)(id, SEL, CGFloat))makeStatusItem)(self, @selector(statusItemWithLength:), length);
    [gStatusItems addObject:item];
    return item;
  });

  NSString *socketPath = @(path);
  dispatch_async(dispatch_get_global_queue(0, 0), ^{ serve(socketPath); });
}
