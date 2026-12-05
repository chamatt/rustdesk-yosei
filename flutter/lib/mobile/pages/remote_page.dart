import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/mobile/widgets/gesture_help.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../common/widgets/overlay.dart';
import '../../common/widgets/dialog.dart';
import '../../common/widgets/remote_input.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/shortcut_model.dart';
import '../../utils/image.dart';
import '../widgets/dialog.dart';
import '../widgets/custom_scale_widget.dart';
import '../yosei/yosei_control_deck.dart';
import '../yosei/yosei_display_helper.dart';
import '../yosei/yosei_gestures.dart';
import '../yosei/yosei_session_overlay.dart';
import '../yosei/yosei_theme.dart';

final initText = '1' * 1024;

// Workaround for Android (default input method, Microsoft SwiftKey keyboard) when using physical keyboard.
// When connecting a physical keyboard, `KeyEvent.physicalKey.usbHidUsage` are wrong is using Microsoft SwiftKey keyboard.
// https://github.com/flutter/flutter/issues/159384
// https://github.com/flutter/flutter/issues/159383
void _disableAndroidSoftKeyboard({bool? isKeyboardVisible}) {
  if (isAndroid) {
    if (isKeyboardVisible != true) {
      // `enable_soft_keyboard` will be set to `true` when clicking the keyboard icon, in `openKeyboard()`.
      gFFI.invokeMethod("enable_soft_keyboard", false);
    }
  }
}

bool handleMobileLocalKeyEvent(KeyEvent event,
    {required bool remoteFocused, required InputModel inputModel}) {
  if (event is KeyUpEvent && inputModel.isViewOnly) {
    // View-only skips normal modifier cleanup; stale physical keys would
    // otherwise look like touch selections in the input helper.
    inputModel.handleKeyUpEventModifiers(event);
  }
  if (!remoteFocused &&
      event is KeyUpEvent &&
      const [
        PhysicalKeyboardKey.controlLeft,
        PhysicalKeyboardKey.controlRight,
        PhysicalKeyboardKey.altLeft,
        PhysicalKeyboardKey.altRight,
        PhysicalKeyboardKey.shiftLeft,
        PhysicalKeyboardKey.shiftRight,
        PhysicalKeyboardKey.metaLeft,
        PhysicalKeyboardKey.metaRight,
      ].contains(event.physicalKey)) {
    // Local UI may consume key-ups while the remote input path still owns
    // the modifiers pressed before focus moved.
    inputModel.handleKeyEvent(event);
  }
  return false;
}

class RemotePage extends StatefulWidget {
  RemotePage(
      {Key? key,
      required this.id,
      this.loginMethod = '',
      this.password,
      this.isSharedPassword,
      this.forceRelay})
      : super(key: key);

  final String id;
  final String loginMethod;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;

  @override
  State<RemotePage> createState() => _RemotePageState(id);
}

class _RemotePageState extends State<RemotePage> with WidgetsBindingObserver {
  Timer? _timer;
  bool _showBar = !isWebDesktop;
  bool _showGestureHelp = false;
  String _value = '';
  Orientation? _currentOrientation;
  final _uniqueKey = UniqueKey();
  Timer? _iosKeyboardWorkaroundTimer;

  final _blockableOverlayState = BlockableOverlayState();

  final keyboardVisibilityController = KeyboardVisibilityController();
  late final StreamSubscription<bool> keyboardSubscription;
  final FocusNode _mobileFocusNode = FocusNode();
  final FocusNode _physicalFocusNode = FocusNode();
  var _showEdit = false; // use soft keyboard

  // Yosei iOS display helper & floating pill state
  YoseiDisplayClient? _yoseiHelper;
  bool _yoseiAutoFit = true;
  bool _yoseiEdgeToEdge = true;
  bool _yoseiHideDock = true;
  bool _yoseiAutoFillWindows = true;
  bool _yoseiAutoKeyboard = true;
  bool _yoseiKeyboardAutoOpened = false;
  bool _yoseiDockLoading = false;
  List<MacAppItem> _yoseiMacApps = const [];
  YoseiDisplayMode _yoseiMode = YoseiDisplayMode.beside;
  YoseiDensity _yoseiDensity = YoseiDensity.large;
  Timer? _yoseiResizeDebounce;
  Timer? _yoseiPostSyncStyleTimer;
  Timer? _yoseiFocusCheckTimer;
  Timer? _yoseiAppsRefreshTimer;
  Timer? _yoseiDeckSyncTimer;
  YoseiDeckMode _yoseiDeckMode = YoseiDeckMode.trackpad;
  YoseiDeckMode _yoseiDeckModeBeforeSysKb = YoseiDeckMode.trackpad;
  YoseiDeckMode? _yoseiDeckModeBeforeAutoKb;
  double _yoseiDeckExpandedHeight = 0.0;
  YoseiModState _sysCtrl = YoseiModState.off;
  YoseiModState _sysAlt = YoseiModState.off;
  YoseiModState _sysCmd = YoseiModState.off;
  YoseiModState _sysShift = YoseiModState.off;
  final Map<String, DateTime> _lastSysModTap = {};
  Size? _yoseiLastLogicalSize;
  bool _iosKeyboardShownForEdit = false;
  final RxInt _yoseiContentVersion = 0.obs;

  Worker? _waylandKeyboardGateWorker;
  bool _waylandKeyboardGateInitialized = false;

  InputModel get inputModel => gFFI.inputModel;
  SessionID get sessionId => gFFI.sessionId;

  final TextEditingController _textController =
      TextEditingController(text: initText);

  _RemotePageState(String id) {
    initSharedStates(id);
    gFFI.chatModel.voiceCallStatus.value = VoiceCallStatus.notStarted;
    gFFI.dialogManager.loadMobileActionsOverlayVisible();
  }

  @override
  void initState() {
    super.initState();
    gFFI.ffiModel.updateEventListener(sessionId, widget.id);
    gFFI.start(
      widget.id,
      loginMethod: widget.loginMethod,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isIOS) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      }
      gFFI.dialogManager
          .showLoading(translate('Connecting...'), onCancel: closeConnection);
    });
    WakelockManager.enable(_uniqueKey);
    _physicalFocusNode.requestFocus();
    HardwareKeyboard.instance.addHandler(_handleLocalKeyEvent);
    gFFI.inputModel.listenToMouse(true);
    gFFI.qualityMonitorModel.checkShowQualityMonitor(sessionId);
    keyboardSubscription =
        keyboardVisibilityController.onChange.listen(onSoftKeyboardChanged);
    gFFI.chatModel
        .changeCurrentKey(MessageKey(widget.id, ChatModel.clientModeID));
    _blockableOverlayState.applyFfi(gFFI);
    if (isIOS) {
      _yoseiAutoFit = YoseiPrefs.autoFit;
      _yoseiEdgeToEdge = YoseiPrefs.edgeToEdge;
      _yoseiHideDock = YoseiPrefs.hideDock;
      _yoseiAutoFillWindows = YoseiPrefs.autoFillWindows;
      _yoseiAutoKeyboard = YoseiPrefs.autoKeyboard;
      _yoseiMode = YoseiPrefs.displayMode;
      _yoseiDensity = YoseiPrefs.density;
      _yoseiDeckMode = YoseiPrefs.deckMode;
      if (_yoseiDeckMode == YoseiDeckMode.systemKeyboard) {
        _yoseiDeckMode = YoseiDeckMode.trackpad;
      }
      _yoseiDeckModeBeforeSysKb = _yoseiDeckMode;
      _yoseiDeckExpandedHeight = YoseiPrefs.deckExpandedHeight;
      YoseiSafeLayout.setDeckState(_yoseiDeckMode, _yoseiDeckExpandedHeight);
      final helperHost = YoseiPrefs.resolveHelperHostForPeer(widget.id);
      if (helperHost != null && helperHost.isNotEmpty) {
        _yoseiHelper = YoseiDisplayClient(
          host: helperHost,
          port: YoseiPrefs.helperPort,
          onVirtualDisplayLost: () {
            if (mounted && _yoseiAutoFit) {
              _syncYoseiVirtualDisplay(force: true);
            }
          },
        );
      }
    }
    gFFI.imageModel.addCallbackOnFirstImage((String peerId) {
      if (isIOS) {
        unawaited(() async {
          await bind.sessionSetViewStyle(
              sessionId: sessionId, value: kRemoteViewStyleAdaptive);
          await gFFI.canvasModel.updateViewStyle();
        }());
        if (_yoseiAutoFit) {
          _syncYoseiVirtualDisplay();
        }
        // Populate persistent safe-area Mac Dock immediately & keep active state fresh.
        unawaited(_refreshYoseiApps());
        _yoseiAppsRefreshTimer?.cancel();
        _yoseiAppsRefreshTimer =
            Timer.periodic(const Duration(seconds: 15), (_) {
          if (mounted && _yoseiHelper != null && !_showEdit) {
            unawaited(_refreshYoseiApps(silent: true));
          }
        });
      }
      gFFI.recordingModel
          .updateStatus(bind.sessionGetIsRecording(sessionId: gFFI.sessionId));
      if (gFFI.recordingModel.start) {
        showToast(translate('Automatically record outgoing sessions'));
      }
      _disableAndroidSoftKeyboard(
          isKeyboardVisible: keyboardVisibilityController.isVisible);
      // Seed shortcut action callbacks once the session is ready, so that
      // global keyboard shortcuts work even if the user never opens the
      // toolbar menu. The returned list is intentionally discarded — the
      // side effect of registering callbacks (inside toolbarControls) is
      // what we want here.
      if (mounted) {
        toolbarControls(context, widget.id, gFFI);
        // Mobile has no DesktopTabController, so tab-switch shortcuts will
        // log a no-handler debug line if a user binds one.
        registerSessionShortcutActions(gFFI);
        _registerMobileChatShortcut();
        registerToolbarShortcuts(context, widget.id, gFFI);
      }
    });
    WidgetsBinding.instance.addObserver(this);

    inputModel.keyboardInputAllowed = true;

    // Wayland sessions may use clipboard-based text input on the controlled side.
    // Require explicit user confirmation before allowing soft-keyboard and
    // clipboard-assisted text input. Physical keyboard events are not gated here.
    _waylandKeyboardGateWorker = ever(gFFI.ffiModel.pi.isSet, (bool isSet) {
      if (isSet) {
        _initWaylandKeyboardGateIfNeeded();
      }
    });
    if (gFFI.ffiModel.pi.isSet.value) {
      _initWaylandKeyboardGateIfNeeded();
    }
  }

  @override
  Future<void> dispose() async {
    HardwareKeyboard.instance.removeHandler(_handleLocalKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    // Close the session up-front. `gFFI.close()` below only calls `sessionClose`
    // after several awaits (canvas save, image update, the `enable_soft_keyboard`
    // platform call), so if the app is backgrounded while this page is disposing,
    // dispose can be suspended before reaching it and the connection is never torn
    // down. The reconnect then re-attaches to the leaked session and is stuck on
    // "Connecting...". Dispatching it here makes teardown happen synchronously on
    // pop; the `sessionClose` in `gFFI.close()` becomes a no-op once removed.
    _yoseiResizeDebounce?.cancel();
    _yoseiPostSyncStyleTimer?.cancel();
    _yoseiFocusCheckTimer?.cancel();
    _yoseiAppsRefreshTimer?.cancel();
    _yoseiDeckSyncTimer?.cancel();
    if (_yoseiHelper != null) {
      unawaited(_yoseiHelper!.teardown());
    }
    unawaited(bind.sessionClose(sessionId: sessionId));
    // https://github.com/flutter/flutter/issues/64935
    super.dispose();
    gFFI.dialogManager.hideMobileActionsOverlay(store: false);
    gFFI.inputModel.listenToMouse(false);
    gFFI.imageModel.disposeImage();
    gFFI.cursorModel.disposeImages();
    await gFFI.invokeMethod("enable_soft_keyboard", true);
    _mobileFocusNode.dispose();
    _physicalFocusNode.dispose();
    clearWaylandKeyboardPromptSuppressedForConnection(sessionId.toString());
    _waylandKeyboardGateWorker?.dispose();
    inputModel.keyboardInputAllowed = true;
    await gFFI.close();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    gFFI.dialogManager.dismissAll();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: SystemUiOverlay.values);
    WakelockManager.disable(_uniqueKey);
    await keyboardSubscription.cancel();
    removeSharedStates(widget.id);
    // `on_voice_call_closed` should be called when the connection is ended.
    // The inner logic of `on_voice_call_closed` will check if the voice call is active.
    // Only one client is considered here for now.
    gFFI.chatModel.onVoiceCallClosed("End connection");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isIOS &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      if (_yoseiHelper != null && _yoseiHelper!.virtualActive) {
        unawaited(_yoseiHelper!.sendHeartbeat(ttlSeconds: 300));
      }
      return;
    }
    if (state == AppLifecycleState.resumed) {
      trySyncClipboard();
      if (isIOS) {
        unawaited(_handleYoseiAppResumed());
      }
    }
  }

  Future<void> _handleYoseiAppResumed() async {
    if (!mounted) return;
    await bind.sessionSetViewStyle(
        sessionId: sessionId, value: kRemoteViewStyleAdaptive);
    await gFFI.canvasModel.updateViewStyle();
    if (_yoseiAutoFit && _yoseiHelper != null) {
      final stillActive = await _yoseiHelper!.sendHeartbeat(ttlSeconds: 300);
      if (!mounted) return;
      if (stillActive != true) {
        await _syncYoseiVirtualDisplay(force: true);
      } else {
        final curSize = _computeYoseiViewportSize();
        final expected =
            YoseiDisplayClient.computeTargetResolution(curSize, _yoseiDensity);
        final matchesHelper = _yoseiHelper!.activeWidth != null &&
            _yoseiHelper!.activeHeight != null &&
            (_yoseiHelper!.activeWidth! - expected.width.toInt()).abs() <= 4 &&
            (_yoseiHelper!.activeHeight! - expected.height.toInt()).abs() <= 4;
        if (!matchesHelper) {
          await _syncYoseiVirtualDisplay(force: true);
        } else {
          await _yoseiHelper!.switchRustDeskToVirtualDisplay(gFFI);
        }
      }
    }
    if (!mounted) return;
    unawaited(_refreshYoseiApps(silent: true));
    setState(() {});
    _yoseiPostSyncStyleTimer?.cancel();
    _yoseiPostSyncStyleTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      gFFI.canvasModel.updateViewStyle();
    });
  }

  // For client side
  // When swithing from other app to this app, try to sync clipboard.
  void trySyncClipboard() {
    gFFI.invokeMethod("try_sync_clipboard");
  }

  bool _shouldGateKeyboardForWayland() {
    if (!(isAndroid || isIOS)) return false;
    final pi = gFFI.ffiModel.pi;
    return pi.platform == kPeerPlatformLinux && pi.isWayland;
  }

  void _initWaylandKeyboardGateIfNeeded() {
    if (!mounted) return;
    if (_waylandKeyboardGateInitialized) return;
    if (!_shouldGateKeyboardForWayland()) return;

    _waylandKeyboardGateInitialized = true;

    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (!shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = true;
      return;
    }

    inputModel.keyboardInputAllowed = false;

    // Ensure soft keyboard is not active before user confirms.
    _showEdit = false;
    gFFI.invokeMethod("enable_soft_keyboard", false);
    _mobileFocusNode.unfocus();
    _physicalFocusNode.requestFocus();
    setState(() {});
  }

  // to-do: It should be better to use transparent color instead of the bgColor.
  // But for now, the transparent color will cause the canvas to be white.
  // I'm sure that the white color is caused by the Overlay widget in BlockableOverlay.
  // But I don't know why and how to fix it.
  Widget emptyOverlay(Color bgColor) => BlockableOverlay(
        /// the Overlay key will be set with _blockableOverlayState in BlockableOverlay
        /// see override build() in [BlockableOverlay]
        state: _blockableOverlayState,
        underlying: Container(
          color: bgColor,
        ),
      );

  void onSoftKeyboardChanged(bool visible) {
    if (!visible) {
      if (isIOS) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      }
      // [pi.version.isNotEmpty] -> check ready or not, avoid login without soft-keyboard
      if (gFFI.chatModel.chatWindowOverlayEntry == null &&
          gFFI.ffiModel.pi.version.isNotEmpty) {
        gFFI.invokeMethod("enable_soft_keyboard", false);
      }

      // Workaround for iOS: physical keyboard input fails after virtual keyboard is hidden
      // https://github.com/flutter/flutter/issues/39900
      // https://github.com/rustdesk/rustdesk/discussions/11843#discussioncomment-13499698 - Virtual keyboard issue
      if (isIOS) {
        if (_showEdit && _iosKeyboardShownForEdit) {
          _showEdit = false;
          _iosKeyboardShownForEdit = false;
          _resetSystemModifiers();
          if (_yoseiDeckMode == YoseiDeckMode.systemKeyboard) {
            _yoseiDeckMode = _yoseiDeckModeBeforeSysKb;
            YoseiSafeLayout.setDeckState(
                _yoseiDeckMode, _yoseiDeckExpandedHeight);
            _yoseiContentVersion.value++;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) gFFI.canvasModel.updateViewStyle();
            });
          }
        }
        _iosKeyboardWorkaroundTimer?.cancel();
        _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 100), () {
          if (!mounted || _showEdit || gFFI.chatModel.inputNode.hasFocus) return;
          _physicalFocusNode.unfocus();
          _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 50), () {
            if (!mounted || _showEdit || gFFI.chatModel.inputNode.hasFocus) return;
            _physicalFocusNode.requestFocus();
          });
        });
      }
    } else {
      _iosKeyboardWorkaroundTimer?.cancel();
      _iosKeyboardWorkaroundTimer = null;
      if (isIOS) {
        if (_showEdit) {
          _iosKeyboardShownForEdit = true;
        }
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
        _timer?.cancel();
        _yoseiContentVersion.value++;
        _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
          if (!mounted || !_showEdit) return;
          if (!_mobileFocusNode.hasFocus) {
            _mobileFocusNode.requestFocus();
          }
          gFFI.canvasModel.updateViewStyle();
        });
      } else {
        _timer?.cancel();
        _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
          if (!mounted || !_showEdit) return;
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
              overlays: SystemUiOverlay.values);
          _mobileFocusNode.requestFocus();
        });
      }
    }
    // update for Scaffold
    setState(() {});
  }

  void _handleIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    var i = newValue.length - 1;
    for (; i >= 0 && newValue[i] != '1'; --i) {}
    var j = oldValue.length - 1;
    for (; j >= 0 && oldValue[j] != '1'; --j) {}
    if (i < j) j = i;
    var subNewValue = newValue.substring(j + 1);
    var subOldValue = oldValue.substring(j + 1);

    // get common prefix of subNewValue and subOldValue
    var common = 0;
    for (;
        common < subOldValue.length &&
            common < subNewValue.length &&
            subNewValue[common] == subOldValue[common];
        ++common) {}

    // get newStr from subNewValue
    var newStr = "";
    if (subNewValue.length > common) {
      newStr = subNewValue.substring(common);
    }

    // Set the value to the old value and early return if is still composing. (1 && 2)
    // 1. The composing range is valid
    // 2. The new string is shorter than the composing range.
    if (_textController.value.isComposingRangeValid) {
      final composingLength = _textController.value.composing.end -
          _textController.value.composing.start;
      if (composingLength > newStr.length) {
        _value = oldValue;
        return;
      }
    }

    // Delete the different part in the old value.
    for (i = 0; i < subOldValue.length - common; ++i) {
      inputModel.inputKey('VK_BACK');
    }

    // Input the new string.
    if (newStr.length > 1) {
      bind.sessionInputString(sessionId: sessionId, value: newStr);
      _consumeArmedSystemModifiers();
    } else if (newStr.isNotEmpty) {
      inputChar(newStr);
    }
  }

  void _handleNonIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    if (oldValue.isNotEmpty &&
        newValue.isNotEmpty &&
        oldValue[0] == '1' &&
        newValue[0] != '1') {
      // clipboard
      oldValue = '';
    }
    // This length-only diff assumes the IME appends at the end. If an IME
    // leaves the caret inside paired punctuation, later insertions can replay
    // the closing symbol: "()" -> "(a)" sends ")" instead of "a". This is a
    // client text-diff issue, independent of the host keyboard layout.
    if (newValue.length == oldValue.length) {
      // ?
    } else if (newValue.length < oldValue.length) {
      final char = 'VK_BACK';
      inputModel.inputKey(char);
    } else {
      final content = newValue.substring(oldValue.length);
      if (content.length > 1) {
        if (oldValue != '' &&
            content.length == 2 &&
            (content == '""' ||
                content == '()' ||
                content == '[]' ||
                content == '<>' ||
                content == "{}" ||
                content == '”“' ||
                content == '《》' ||
                content == '（）' ||
                content == '【】')) {
          // can not only input content[0], because when input ], [ are also auo insert, which cause ] never be input
          bind.sessionInputString(sessionId: sessionId, value: content);
          _openKeyboardUnlocked();
          return;
        }
        bind.sessionInputString(sessionId: sessionId, value: content);
      } else {
        inputChar(content);
      }
    }
  }

  // handle mobile virtual keyboard
  void handleSoftKeyboardInput(String newValue) {
    if (!inputModel.keyboardInputAllowed) {
      return;
    }
    if (isIOS) {
      _handleIOSSoftKeyboardInput(newValue);
    } else {
      _handleNonIOSSoftKeyboardInput(newValue);
    }
  }

  void _syncSystemModifiersToInputModel() {
    inputModel.ctrl = _sysCtrl != YoseiModState.off;
    inputModel.alt = _sysAlt != YoseiModState.off;
    inputModel.command = _sysCmd != YoseiModState.off;
    inputModel.shift = _sysShift != YoseiModState.off;
  }

  void _toggleSystemModifier(String id) {
    final now = DateTime.now();
    final prev = _lastSysModTap[id];
    _lastSysModTap[id] = now;
    final isDouble = prev != null && now.difference(prev).inMilliseconds < 320;

    YoseiModState nextState(YoseiModState cur) {
      if (isDouble && cur != YoseiModState.locked) return YoseiModState.locked;
      if (cur == YoseiModState.off) return YoseiModState.armed;
      return YoseiModState.off;
    }

    setState(() {
      switch (id) {
        case 'ctrl':
          _sysCtrl = nextState(_sysCtrl);
          break;
        case 'alt':
          _sysAlt = nextState(_sysAlt);
          break;
        case 'cmd':
          _sysCmd = nextState(_sysCmd);
          break;
        case 'shift':
          _sysShift = nextState(_sysShift);
          break;
      }
      _syncSystemModifiersToInputModel();
    });
  }

  void _consumeArmedSystemModifiers() {
    bool changed = false;
    if (_sysCtrl == YoseiModState.armed) {
      _sysCtrl = YoseiModState.off;
      changed = true;
    }
    if (_sysAlt == YoseiModState.armed) {
      _sysAlt = YoseiModState.off;
      changed = true;
    }
    if (_sysCmd == YoseiModState.armed) {
      _sysCmd = YoseiModState.off;
      changed = true;
    }
    if (_sysShift == YoseiModState.armed) {
      _sysShift = YoseiModState.off;
      changed = true;
    }
    if (changed) {
      _syncSystemModifiersToInputModel();
      if (mounted) setState(() {});
    }
  }

  void _resetSystemModifiers() {
    _sysCtrl = YoseiModState.off;
    _sysAlt = YoseiModState.off;
    _sysCmd = YoseiModState.off;
    _sysShift = YoseiModState.off;
    _syncSystemModifiersToInputModel();
  }

  String _mapCharToVkForShortcut(String char) {
    final lower = char.toLowerCase();
    if (lower.length == 1) {
      final code = lower.codeUnitAt(0);
      if (code >= 97 && code <= 122) return 'VK_${lower.toUpperCase()}';
      if (code >= 48 && code <= 57) return 'VK_$lower';
    }
    return char;
  }

  void inputChar(String char) {
    if (!inputModel.keyboardInputAllowed || char.isEmpty) {
      return;
    }
    final hasNonShiftMod =
        inputModel.ctrl || inputModel.alt || inputModel.command;
    if (char == '\n') {
      inputModel.inputKey('VK_RETURN');
    } else if (char == ' ') {
      inputModel.inputKey('VK_SPACE');
    } else if (isIOS && hasNonShiftMod) {
      inputModel.inputKey(_mapCharToVkForShortcut(char));
    } else if (isIOS && char.codeUnitAt(0) > 127) {
      // Send accented characters (e.g. ç, ã, é) & symbols as Unicode text on macOS.
      bind.sessionInputString(sessionId: sessionId, value: char);
    } else {
      inputModel.inputKey(char);
    }
    if (isIOS) {
      _consumeArmedSystemModifiers();
    }
  }

  void openKeyboard() {
    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = false;
      showWaylandKeyboardInputWarningDialog(
        id: widget.id,
        connectionId: sessionId.toString(),
        ffi: gFFI,
        onEnable: () async {
          _openKeyboardUnlocked();
        },
      );
      return;
    }
    _openKeyboardUnlocked();
  }

  void _openKeyboardUnlocked() {
    inputModel.keyboardInputAllowed = true;
    _iosKeyboardWorkaroundTimer?.cancel();
    _iosKeyboardWorkaroundTimer = null;
    _iosKeyboardShownForEdit = false;
    gFFI.invokeMethod("enable_soft_keyboard", true);
    // destroy first, so that our _value trick can work
    _value = initText;
    _textController.text = _value;
    _textController.selection =
        TextSelection.collapsed(offset: _textController.text.length);
    if (isIOS) {
      _timer?.cancel();
      setState(() => _showEdit = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_showEdit) return;
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
        _mobileFocusNode.requestFocus();
      });
      _timer = Timer(const Duration(milliseconds: 80), () {
        if (!mounted || !_showEdit) return;
        if (!_mobileFocusNode.hasFocus) {
          _mobileFocusNode.requestFocus();
        }
      });
      return;
    }
    setState(() => _showEdit = false);
    _timer?.cancel();
    _timer = Timer(kMobileDelaySoftKeyboard, () {
      // show now, and sleep a while to requestFocus to
      // make sure edit ready, so that keyboard won't show/hide/show/hide happen
      setState(() => _showEdit = true);
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        _mobileFocusNode.requestFocus();
      });
    });
  }

  /// Stable logical viewport size for the Yosei virtual display (ignores
  /// transient soft-keyboard `viewInsets.bottom` so opening the keyboard never
  /// resizes the Mac display).
  Size _computeYoseiViewportSize() {
    final mq = MediaQuery.of(context);
    // Size the Mac virtual display to the exact unobstructed frame between
    // the Dynamic Island / notch bar and the persistent bottom safe-area dock.
    return YoseiSafeLayout.compute(mq, includeKeyboard: false).zoomedOutFitSize;
  }

  Future<void> _syncYoseiVirtualDisplay({bool force = false}) async {
    if (!isIOS || !mounted || _yoseiHelper == null) return;
    if (!_yoseiAutoFit) {
      await _yoseiHelper!.teardown();
      if (mounted) setState(() {});
      return;
    }
    final size = _computeYoseiViewportSize();
    if (size.width < 100 || size.height < 100) return;
    if (!force &&
        _yoseiLastLogicalSize != null &&
        (_yoseiLastLogicalSize!.width - size.width).abs() < 12 &&
        (_yoseiLastLogicalSize!.height - size.height).abs() < 12 &&
        _yoseiHelper!.virtualActive) {
      return;
    }
    _yoseiLastLogicalSize = size;
    final ok = await _yoseiHelper!.activateDisplay(
      logicalScreenSize: size,
      density: _yoseiDensity,
      mode: _yoseiMode,
      hideDock: _yoseiHideDock,
      autoFillWindows: _yoseiAutoFillWindows,
      refreshRate: 60,
    );
    if (ok && mounted) {
      await _yoseiHelper!.switchRustDeskToVirtualDisplay(gFFI);
      // macOS finishes HiDPI 1x -> 2x mode transition ~1–2s after creation;
      // re-sync canvas scale once the final 2x display rect arrives.
      _yoseiPostSyncStyleTimer?.cancel();
      _yoseiPostSyncStyleTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        gFFI.canvasModel.updateViewStyle();
        Timer(const Duration(milliseconds: 1400), () {
          if (!mounted) return;
          gFFI.canvasModel.updateViewStyle();
        });
      });
    }
    if (mounted) setState(() {});
  }

  void _scheduleDeckVirtualDisplaySync() {
    if (!isIOS || !_yoseiAutoFit || _yoseiHelper == null) return;
    _yoseiDeckSyncTimer?.cancel();
    _yoseiDeckSyncTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      _syncYoseiVirtualDisplay();
    });
  }

  void _setYoseiDeckMode(YoseiDeckMode mode, {bool persist = true}) {
    if (!mounted) return;
    final prevMode = _yoseiDeckMode;
    if (prevMode == mode && mode != YoseiDeckMode.systemKeyboard) return;
    if (persist) {
      _yoseiDeckModeBeforeAutoKb = null;
      _yoseiKeyboardAutoOpened = false;
    }
    if (mode == YoseiDeckMode.systemKeyboard) {
      if (prevMode != YoseiDeckMode.systemKeyboard) {
        _yoseiDeckModeBeforeSysKb = prevMode;
      }
      _yoseiDeckMode = mode;
      YoseiSafeLayout.setDeckState(_yoseiDeckMode, _yoseiDeckExpandedHeight);
      _yoseiContentVersion.value++;
      setState(() {});
      openKeyboard();
      return;
    }
    if (_showEdit) {
      _dismissSoftKeyboard(restoreDeck: false);
    }
    _yoseiDeckMode = mode;
    _yoseiDeckModeBeforeSysKb = mode;
    YoseiSafeLayout.setDeckState(_yoseiDeckMode, _yoseiDeckExpandedHeight);
    if (persist) {
      unawaited(YoseiPrefs.setDeckMode(mode));
    }
    _yoseiContentVersion.value++;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      gFFI.canvasModel.updateViewStyle();
    });
    final prevExpanded = prevMode == YoseiDeckMode.trackpad ||
        prevMode == YoseiDeckMode.keyboard ||
        prevMode == YoseiDeckMode.systemKeyboard;
    final nextExpanded =
        mode == YoseiDeckMode.trackpad || mode == YoseiDeckMode.keyboard;
    if (prevExpanded != nextExpanded) {
      _scheduleDeckVirtualDisplaySync();
    }
  }

  void _onYoseiDeckLiveHeightChanged(double height) {
    if (!mounted) return;
    _yoseiDeckExpandedHeight = height;
    YoseiSafeLayout.setDeckState(_yoseiDeckMode, _yoseiDeckExpandedHeight);
    _yoseiContentVersion.value++;
    setState(() {});
    gFFI.canvasModel.updateViewStyle();
  }

  void _onYoseiDeckHeightCommitted(double height) {
    if (!mounted) return;
    _yoseiDeckExpandedHeight = height;
    YoseiSafeLayout.setDeckState(_yoseiDeckMode, _yoseiDeckExpandedHeight);
    unawaited(YoseiPrefs.setDeckExpandedHeight(height));
    _yoseiContentVersion.value++;
    setState(() {});
    gFFI.canvasModel.updateViewStyle();
    _scheduleDeckVirtualDisplaySync();
  }

  void _dismissSoftKeyboard({bool restoreDeck = true}) {
    _timer?.cancel();
    _iosKeyboardShownForEdit = false;
    _yoseiKeyboardAutoOpened = false;
    _resetSystemModifiers();
    if (restoreDeck && isIOS && _yoseiDeckMode == YoseiDeckMode.systemKeyboard) {
      _yoseiDeckMode = _yoseiDeckModeBeforeSysKb;
      YoseiSafeLayout.setDeckState(_yoseiDeckMode, _yoseiDeckExpandedHeight);
      _yoseiContentVersion.value++;
    }
    setState(() {
      _showEdit = false;
    });
    gFFI.invokeMethod("enable_soft_keyboard", false);
    _mobileFocusNode.unfocus();
    _physicalFocusNode.requestFocus();
    if (restoreDeck && isIOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) gFFI.canvasModel.updateViewStyle();
      });
    }
  }

  void _scheduleYoseiFocusKeyboardCheck({int delayMs = 180}) {
    if (!isIOS || !_yoseiAutoKeyboard || _yoseiHelper == null) return;
    _yoseiFocusCheckTimer?.cancel();
    _yoseiFocusCheckTimer = Timer(Duration(milliseconds: delayMs), () async {
      if (!mounted || !_yoseiAutoKeyboard || _yoseiHelper == null) return;
      final info = await _yoseiHelper!.queryFocusedInput();
      if (!mounted || info == null || !info.accessibilityGranted) return;
      if (info.isTextInput) {
        if (_yoseiDeckMode != YoseiDeckMode.systemKeyboard &&
            _yoseiDeckMode != YoseiDeckMode.keyboard) {
          _yoseiDeckModeBeforeAutoKb ??= _yoseiDeckMode;
          _yoseiKeyboardAutoOpened = true;
          _setYoseiDeckMode(YoseiDeckMode.systemKeyboard, persist: false);
        }
      } else if (_yoseiKeyboardAutoOpened) {
        _yoseiKeyboardAutoOpened = false;
        final restore = _yoseiDeckModeBeforeAutoKb ?? _yoseiDeckModeBeforeSysKb;
        _yoseiDeckModeBeforeAutoKb = null;
        if (_showEdit) {
          _dismissSoftKeyboard(restoreDeck: false);
        }
        if (restore != _yoseiDeckMode) {
          _setYoseiDeckMode(restore, persist: false);
        }
      }
    });
  }

  Future<void> _refreshYoseiApps({bool silent = false}) async {
    if (_yoseiHelper == null || !mounted) return;
    if (!silent) {
      setState(() => _yoseiDockLoading = true);
    }
    final apps = await _yoseiHelper!.fetchApps();
    if (!mounted) return;
    setState(() {
      if (apps.isNotEmpty || !silent) {
        _yoseiMacApps = apps;
      }
      _yoseiDockLoading = false;
    });
  }

  void _openYoseiActionsSheet() {
    showYoseiActionsSheet(
      context: context,
      sessionId: sessionId,
      onOpenRustDeskDisplayOptions: () {
        setState(() => _showEdit = false);
        showOptions(context, widget.id, gFFI.dialogManager);
      },
      onOpenRustDeskFullActions: () {
        setState(() => _showEdit = false);
        showActions(widget.id);
      },
      onOpenChat: () => onPressedTextChat(widget.id),
      onDisconnect: () => clientClose(sessionId, gFFI),
    );
  }

  Widget _buildYoseiRemoteCanvas() {
    return OrientationBuilder(builder: (ctx, orientation) {
      if (_currentOrientation != orientation) {
        Timer(const Duration(milliseconds: 200), () {
          if (!mounted) return;
          gFFI.dialogManager.resetMobileActionsOverlay(ffi: gFFI);
          _currentOrientation = orientation;
          gFFI.canvasModel.updateViewStyle();
          if (_yoseiAutoFit && _yoseiHelper != null) {
            _yoseiResizeDebounce?.cancel();
            _yoseiResizeDebounce = Timer(const Duration(milliseconds: 300), () {
              _syncYoseiVirtualDisplay(force: true);
            });
          }
        });
      }
      final mobileBody = Container(
        color: YoseiColors.bg,
        child: inputModel.isPhysicalMouse.value
            ? getBodyForMobile()
            : YoseiMultiTouchLayer(
                sessionId: sessionId,
                onToggleControls: _openYoseiActionsSheet,
                child: RawTouchGestureDetectorRegion(
                  child: getBodyForMobile(),
                  ffi: gFFI,
                  onRemoteTap: _scheduleYoseiFocusKeyboardCheck,
                ),
              ),
      );
      final layout = YoseiSafeLayout.compute(MediaQuery.of(ctx));
      return Padding(
        padding: EdgeInsets.only(
          top: layout.topInset,
          left: layout.leftInset,
          right: layout.rightInset,
          bottom: layout.bottomDeckInset,
        ),
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withOpacity(0.10),
              width: 0.85,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: mobileBody,
          ),
        ),
      );
    });
  }

  Widget _buildYoseiIOSPage(BuildContext context, bool keyboardIsVisible) {
    return WillPopScope(
      onWillPop: () async {
        clientClose(sessionId, gFFI);
        return false;
      },
      child: Scaffold(
        backgroundColor: YoseiColors.bg,
        // YoseiSafeLayout handles live viewInsets.bottom directly so Overlay,
        // CanvasModel, and the Liquid Glass keyboard header share one exact height
        // with zero double-subtraction or black void.
        resizeToAvoidBottomInset: false,
        body: Obx(
          () => getRawPointerAndKeyBody(
            Stack(
              fit: StackFit.expand,
              children: [
                Overlay(
                  initialEntries: [
                    OverlayEntry(builder: (context) {
                      return Obx(() {
                        // Touch reactive version so edge-to-edge/mouse toggles rebuild cleanly.
                        final _ = _yoseiContentVersion.value;
                        return Container(
                          color: YoseiColors.bg,
                          child: _buildYoseiRemoteCanvas(),
                        );
                      });
                    }),
                  ],
                ),
                // Mount iOS soft-keyboard TextFormField outside Overlay so setState(_showEdit = true)
                // mounts it immediately and _mobileFocusNode.requestFocus() presents UIKit's keyboard.
                if (_showEdit)
                  Positioned(
                    left: 0,
                    top: 0,
                    width: 1,
                    height: 1,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.0,
                        child: TextFormField(
                          textInputAction: TextInputAction.newline,
                          autocorrect: false,
                          enableSuggestions: false,
                          autofocus: true,
                          focusNode: _mobileFocusNode,
                          maxLines: null,
                          controller: _textController,
                          keyboardType: TextInputType.multiline,
                          keyboardAppearance: Brightness.dark,
                          onChanged: handleSoftKeyboardInput,
                        ),
                      ),
                    ),
                  ),
              if (gFFI.ffiModel.pi.isSet.isTrue &&
                  gFFI.ffiModel.pi.displays.isNotEmpty)
                AnimatedBuilder(
                  animation:
                      Listenable.merge([gFFI.canvasModel, gFFI.imageModel]),
                  builder: (ctx, _) {
                    final layout = YoseiSafeLayout.compute(
                      MediaQuery.of(ctx),
                      includeKeyboard: true,
                    );
                    final minScale = gFFI.imageModel.minScale;
                    final isZoomedIn = gFFI.imageModel.image != null &&
                        gFFI.canvasModel.scale > minScale * 1.04;
                    void openScreensSheet() {
                      showYoseiScreensSheet(
                        context: context,
                        ffi: gFFI,
                        autoFitEnabled: _yoseiAutoFit,
                        edgeToEdgeEnabled: _yoseiEdgeToEdge,
                        hideDockEnabled: _yoseiHideDock,
                        autoFillWindowsEnabled: _yoseiAutoFillWindows,
                        autoKeyboardEnabled: _yoseiAutoKeyboard,
                        displayMode: _yoseiMode,
                        density: _yoseiDensity,
                        helperClient: _yoseiHelper,
                        onUpdateDisplayConfig: ({
                          bool? autoFit,
                          bool? edgeToEdge,
                          bool? hideDock,
                          bool? autoFillWindows,
                          bool? autoKeyboard,
                          YoseiDisplayMode? mode,
                          YoseiDensity? density,
                        }) async {
                          if (autoFit != null) {
                            _yoseiAutoFit = autoFit;
                            await YoseiPrefs.setAutoFit(autoFit);
                          }
                          if (edgeToEdge != null) {
                            _yoseiEdgeToEdge = edgeToEdge;
                            await YoseiPrefs.setEdgeToEdge(edgeToEdge);
                            _yoseiContentVersion.value++;
                          }
                          if (hideDock != null) {
                            _yoseiHideDock = hideDock;
                            await YoseiPrefs.setHideDock(hideDock);
                          }
                          if (autoFillWindows != null) {
                            _yoseiAutoFillWindows = autoFillWindows;
                            await YoseiPrefs.setAutoFillWindows(
                                autoFillWindows);
                          }
                          if (autoKeyboard != null) {
                            _yoseiAutoKeyboard = autoKeyboard;
                            await YoseiPrefs.setAutoKeyboard(autoKeyboard);
                          }
                          if (mode != null) {
                            _yoseiMode = mode;
                            await YoseiPrefs.setDisplayMode(mode);
                          }
                          if (density != null) {
                            _yoseiDensity = density;
                            await YoseiPrefs.setDensity(density);
                          }
                          if (mounted) setState(() {});
                          await _syncYoseiVirtualDisplay(force: true);
                          await gFFI.canvasModel.updateViewStyle();
                        },
                      );
                    }

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (isZoomedIn)
                          Positioned(
                            right: layout.rightInset + 10,
                            bottom: layout.bottomDeckInset + 10,
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                gFFI.canvasModel.resetOffset();
                              },
                              child: YoseiGlass(
                                borderRadius: 999,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 6),
                                color: YoseiColors.glassStrong,
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.fit_screen_rounded,
                                      size: 14,
                                      color: YoseiColors.bronze,
                                    ),
                                    SizedBox(width: 5),
                                    Text(
                                      'Fit',
                                      style: TextStyle(
                                        color: YoseiColors.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        YoseiControlDeck(
                          layout: layout,
                          mode: _yoseiDeckMode,
                          expandedHeight: _yoseiDeckExpandedHeight,
                          ffi: gFFI,
                          sessionId: sessionId,
                          virtualDisplayActive:
                              _yoseiHelper?.virtualActive ?? false,
                          apps: _yoseiMacApps,
                          appsLoading: _yoseiDockLoading,
                          onModeChanged: (m) => _setYoseiDeckMode(m),
                          onLiveHeightChanged: _onYoseiDeckLiveHeightChanged,
                          onHeightCommitted: _onYoseiDeckHeightCommitted,
                          onOpenSystemKeyboard: () => _setYoseiDeckMode(
                            YoseiDeckMode.systemKeyboard,
                            persist: false,
                          ),
                          onDismissSystemKeyboard: () =>
                              _dismissSoftKeyboard(restoreDeck: true),
                          sysCtrlState: _sysCtrl,
                          sysAltState: _sysAlt,
                          sysCmdState: _sysCmd,
                          sysShiftState: _sysShift,
                          onToggleSystemModifier: _toggleSystemModifier,
                          onConsumeArmedSystemModifiers:
                              _consumeArmedSystemModifiers,
                          onOpenScreens: openScreensSheet,
                          onOpenActions: _openYoseiActionsSheet,
                          onFillWindow: () async {
                            final ok =
                                await _yoseiHelper?.fillFrontWindow() ?? false;
                            if (!ok && mounted) {
                              await _yoseiHelper?.openAccessibilitySettings();
                            }
                          },
                          onSpotlight: () {
                            sendMacShortcut(
                              sessionId,
                              'VK_SPACE',
                              command: true,
                            );
                            if (_yoseiAutoKeyboard) {
                              _yoseiDeckModeBeforeAutoKb ??= _yoseiDeckMode;
                              _yoseiKeyboardAutoOpened = true;
                              _setYoseiDeckMode(
                                YoseiDeckMode.systemKeyboard,
                                persist: false,
                              );
                            }
                          },
                          onSelectApp: (app) async {
                            await _yoseiHelper?.activateApp(
                              app.bundleId,
                              fillScreen: _yoseiAutoFillWindows,
                            );
                            Future.delayed(
                              const Duration(milliseconds: 450),
                              () => _refreshYoseiApps(silent: true),
                            );
                          },
                          onRemotePointerClick: () =>
                              _scheduleYoseiFocusKeyboardCheck(),
                        ),
                      ],
                    );
                  },
                ),
            ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomWidget() => _showGestureHelp
      ? getGestureHelp()
      : (_showBar && gFFI.ffiModel.pi.displays.isNotEmpty
          ? getBottomAppBar()
          : Offstage());

  @override
  Widget build(BuildContext context) {
    final keyboardIsVisible =
        keyboardVisibilityController.isVisible && _showEdit;
    final showActionButton = !_showBar || keyboardIsVisible || _showGestureHelp;
    if (isIOS) {
      return _buildYoseiIOSPage(context, keyboardIsVisible);
    }

    return WillPopScope(
      onWillPop: () async {
        clientClose(sessionId, gFFI);
        return false;
      },
      child: Scaffold(
          // workaround for https://github.com/rustdesk/rustdesk/issues/3131
          floatingActionButtonLocation: keyboardIsVisible
              ? FABLocation(FloatingActionButtonLocation.endFloat, 0, -35)
              : null,
          floatingActionButton: !showActionButton
              ? null
              : FloatingActionButton(
                  mini: !keyboardIsVisible,
                  child: Icon(
                    (keyboardIsVisible || _showGestureHelp)
                        ? Icons.expand_more
                        : Icons.expand_less,
                    color: Colors.white,
                  ),
                  backgroundColor: MyTheme.accent,
                  onPressed: () {
                    setState(() {
                      if (keyboardIsVisible) {
                        _showEdit = false;
                        gFFI.invokeMethod("enable_soft_keyboard", false);
                        _mobileFocusNode.unfocus();
                        _physicalFocusNode.requestFocus();
                      } else if (_showGestureHelp) {
                        _showGestureHelp = false;
                      } else {
                        _showBar = !_showBar;
                      }
                    });
                  }),
          bottomNavigationBar: Obx(() => Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  gFFI.ffiModel.pi.isSet.isTrue &&
                          gFFI.ffiModel.waitForFirstImage.isTrue
                      ? emptyOverlay(MyTheme.canvasColor)
                      : () {
                          gFFI.ffiModel.tryShowAndroidActionsOverlay();
                          return Offstage();
                        }(),
                  _bottomWidget(),
                  gFFI.ffiModel.pi.isSet.isFalse
                      ? emptyOverlay(MyTheme.canvasColor)
                      : Offstage(),
                ],
              )),
          body: Obx(
            () => getRawPointerAndKeyBody(Overlay(
              initialEntries: [
                OverlayEntry(builder: (context) {
                  return Container(
                    color: kColorCanvas,
                    child: isWebDesktop
                        ? getBodyForDesktopWithListener()
                        : SafeArea(
                            child:
                                OrientationBuilder(builder: (ctx, orientation) {
                              if (_currentOrientation != orientation) {
                                Timer(const Duration(milliseconds: 200), () {
                                  gFFI.dialogManager
                                      .resetMobileActionsOverlay(ffi: gFFI);
                                  _currentOrientation = orientation;
                                  gFFI.canvasModel.updateViewStyle();
                                });
                              }
                              return Container(
                                color: MyTheme.canvasColor,
                                child: inputModel.isPhysicalMouse.value
                                    ? getBodyForMobile()
                                    : RawTouchGestureDetectorRegion(
                                        child: getBodyForMobile(),
                                        ffi: gFFI,
                                      ),
                              );
                            }),
                          ),
                  );
                })
              ],
            )),
          )),
    );
  }

  bool _handleLocalKeyEvent(KeyEvent event) => handleMobileLocalKeyEvent(event,
      remoteFocused: _physicalFocusNode.hasPrimaryFocus, inputModel: inputModel);

  Widget getRawPointerAndKeyBody(Widget child) {
    final ffiModel = Provider.of<FfiModel>(context);
    return RawPointerMouseRegion(
      cursor: ffiModel.keyboard ? SystemMouseCursors.none : MouseCursor.defer,
      inputModel: inputModel,
      // Disable RawKeyFocusScope before the connecting is established.
      // The "Delete" key on the soft keyboard may be grabbed when inputting the password dialog.
      child: gFFI.ffiModel.pi.isSet.isTrue
          ? RawKeyFocusScope(
              focusNode: _physicalFocusNode,
              inputModel: inputModel,
              child: child)
          : child,
    );
  }

  Widget getBottomAppBar() {
    final ffiModel = Provider.of<FfiModel>(context);
    return BottomAppBar(
      elevation: 10,
      color: MyTheme.accent,
      child: Row(
        mainAxisSize: MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
              children: <Widget>[
                    IconButton(
                      color: Colors.white,
                      icon: Icon(Icons.clear),
                      onPressed: () {
                        clientClose(sessionId, gFFI);
                      },
                    ),
                    if (bind.mainGetBuildinOption(
                            key: kOptionHideToolbarDisplaySettings) !=
                        'Y')
                      IconButton(
                        color: Colors.white,
                        icon: Icon(Icons.tv),
                        onPressed: () {
                          setState(() => _showEdit = false);
                          showOptions(context, widget.id, gFFI.dialogManager);
                        },
                      )
                  ] +
                  (isWebDesktop || ffiModel.viewOnly || !ffiModel.keyboard
                      ? []
                      : gFFI.ffiModel.isPeerAndroid
                          ? [
                              IconButton(
                                  color: Colors.white,
                                  icon: Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              IconButton(
                                color: Colors.white,
                                icon: const Icon(Icons.build),
                                onPressed: () => gFFI.dialogManager
                                    .toggleMobileActionsOverlay(ffi: gFFI),
                              )
                            ]
                          : [
                              IconButton(
                                  color: Colors.white,
                                  icon: Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              if (bind.mainGetBuildinOption(
                                      key: kOptionHideToolbarKeyboardSettings) !=
                                  'Y')
                                IconButton(
                                  color: Colors.white,
                                  icon: Icon(gFFI.ffiModel.touchMode
                                      ? Icons.touch_app
                                      : Icons.mouse),
                                  onPressed: () => setState(
                                      () => _showGestureHelp = !_showGestureHelp),
                                ),
                            ]) +
                  (isWeb
                      ? []
                      : <Widget>[
                          futureBuilder(
                              future: gFFI.invokeMethod(
                                  "get_value", "KEY_IS_SUPPORT_VOICE_CALL"),
                              hasData: (isSupportVoiceCall) => IconButton(
                                    color: Colors.white,
                                    icon: isAndroid && isSupportVoiceCall
                                        ? SvgPicture.asset('assets/chat.svg',
                                            colorFilter: ColorFilter.mode(
                                                Colors.white, BlendMode.srcIn))
                                        : Icon(Icons.message),
                                    onPressed: () =>
                                        isAndroid && isSupportVoiceCall
                                            ? showChatOptions(widget.id)
                                            : onPressedTextChat(widget.id),
                                  ))
                        ]) +
                  [
                    IconButton(
                      color: Colors.white,
                      icon: Icon(Icons.more_vert),
                      onPressed: () {
                        setState(() => _showEdit = false);
                        showActions(widget.id);
                      },
                    ),
                  ]),
          Obx(() => IconButton(
                color: Colors.white,
                icon: Icon(Icons.expand_more),
                onPressed: gFFI.ffiModel.waitForFirstImage.isTrue
                    ? null
                    : () {
                        setState(() => _showBar = !_showBar);
                      },
              )),
        ],
      ),
    );
  }

  bool get showCursorPaint =>
      !gFFI.ffiModel.isPeerAndroid &&
      !gFFI.canvasModel.cursorEmbedded &&
      !gFFI.inputModel.relativeMouseMode.value;

  Widget getBodyForMobile() {
    return Container(
        color: isIOS ? YoseiColors.bg : MyTheme.canvasColor,
        child: Stack(children: () {
          final paints = <Widget>[
            Positioned.fill(child: ImagePaint(ffiModel: gFFI.ffiModel)),
            Positioned(
              top: 10,
              right: 10,
              child: QualityMonitor(gFFI.qualityMonitorModel),
            ),
            Obx(() {
              final chatKeyboardRequested =
                  gFFI.chatModel.softKeyboardRequested.value;
              if (isIOS) return const Offstage();
              return KeyHelpTools(
                  keyboardIsVisible: keyboardVisibilityController.isVisible &&
                      (_showEdit || chatKeyboardRequested),
                  showGestureHelp: _showGestureHelp);
            }),
            if (!isIOS)
              SizedBox(
                width: 0,
                height: 0,
                child: !_showEdit
                    ? Container()
                    : TextFormField(
                        textInputAction: TextInputAction.newline,
                        autocorrect: false,
                        // Flutter 3.16.9 Android.
                        // `enableSuggestions` causes secure keyboard to be shown.
                        // https://github.com/flutter/flutter/issues/139143
                        // https://github.com/flutter/flutter/issues/146540
                        // enableSuggestions: false,
                        autofocus: true,
                        focusNode: _mobileFocusNode,
                        maxLines: null,
                        controller: _textController,
                        // trick way to make backspace work always
                        keyboardType: TextInputType.multiline,
                        // `onChanged` may be called depending on the input method if this widget is wrapped in
                        // `Focus(onKeyEvent: ..., child: ...)`
                        // For `Backspace` button in the soft keyboard:
                        // en/fr input method:
                        //      1. The button will not trigger `onKeyEvent` if the text field is not empty.
                        //      2. The button will trigger `onKeyEvent` if the text field is empty.
                        // ko/zh/ja input method: the button will trigger `onKeyEvent`
                        //                     and the event will not popup if `KeyEventResult.handled` is returned.
                        onChanged: handleSoftKeyboardInput,
                      ).workaroundFreezeLinuxMint(),
              ),
          ];
          if (showCursorPaint) {
            paints.add(Positioned.fill(child: CursorPaint(widget.id)));
          }
          if (gFFI.ffiModel.touchMode) {
            paints.add(FloatingMouse(
              ffi: gFFI,
            ));
          } else {
            paints.add(FloatingMouseWidgets(
              ffi: gFFI,
            ));
          }
          return paints;
        }()));
  }

  Widget getBodyForDesktopWithListener() {
    final ffiModel = Provider.of<FfiModel>(context);
    var paints = <Widget>[ImagePaint(ffiModel: ffiModel)];
    if (showCursorPaint) {
      final cursor = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: 'show-remote-cursor');
      if (ffiModel.keyboard || cursor) {
        paints.add(CursorPaint(widget.id));
      }
    }
    return Container(
        color: MyTheme.canvasColor, child: Stack(children: paints));
  }

  List<TTextMenu> _getMobileActionMenus() {
    if (gFFI.ffiModel.pi.platform != kPeerPlatformAndroid ||
        !gFFI.ffiModel.keyboard) {
      return [];
    }
    final enabled = versionCmp(gFFI.ffiModel.pi.version, '1.2.7') >= 0;
    if (!enabled) return [];
    return [
      TTextMenu(
        child: Text(translate('Back')),
        onPressed: () => gFFI.inputModel.onMobileBack(),
      ),
      TTextMenu(
        child: Text(translate('Home')),
        onPressed: () => gFFI.inputModel.onMobileHome(),
      ),
      TTextMenu(
        child: Text(translate('Apps')),
        onPressed: () => gFFI.inputModel.onMobileApps(),
      ),
      TTextMenu(
        child: Text(translate('Volume up')),
        onPressed: () => gFFI.inputModel.onMobileVolumeUp(),
      ),
      TTextMenu(
        child: Text(translate('Volume down')),
        onPressed: () => gFFI.inputModel.onMobileVolumeDown(),
      ),
      TTextMenu(
        child: Text(translate('Power')),
        onPressed: () => gFFI.inputModel.onMobilePower(),
      ),
    ];
  }

  void showActions(String id) async {
    final size = MediaQuery.of(context).size;
    final x = 120.0;
    final y = size.height;
    final mobileActionMenus = _getMobileActionMenus();
    final menus = toolbarControls(context, id, gFFI);
    if (isIOS) {
      await showYoseiAllToolsSheet(
        context: context,
        items: [...mobileActionMenus, ...menus],
      );
      return;
    }

    final List<PopupMenuEntry<int>> more = [
      ...mobileActionMenus
          .asMap()
          .entries
          .map((e) =>
              PopupMenuItem<int>(child: e.value.getChild(), value: e.key))
          .toList(),
      if (mobileActionMenus.isNotEmpty) PopupMenuDivider(),
      ...menus
          .asMap()
          .entries
          .map((e) => PopupMenuItem<int>(
              child: e.value.getChild(),
              value: e.key + mobileActionMenus.length))
          .toList(),
    ];
    () async {
      var index = await showMenu(
        context: context,
        position: RelativeRect.fromLTRB(x, y, x, y),
        items: more,
        elevation: 8,
      );
      if (index != null) {
        if (index < mobileActionMenus.length) {
          mobileActionMenus[index].onPressed?.call();
        } else if (index < mobileActionMenus.length + more.length) {
          menus[index - mobileActionMenus.length].onPressed?.call();
        }
      }
    }();
  }

  void _registerMobileChatShortcut() {
    if (!isMobile) return;
    gFFI.shortcutModel.register(kShortcutActionToggleChat,
        () => onPressedTextChat(widget.id, requestSoftKeyboard: false));
  }

  onPressedTextChat(String id, {bool requestSoftKeyboard = true}) {
    if (gFFI.chatModel.chatWindowOverlayEntry == null) {
      setState(() => _showEdit = false);
    }
    gFFI.chatModel.changeCurrentKey(MessageKey(id, ChatModel.clientModeID));
    gFFI.chatModel.toggleChatOverlay(requestSoftKeyboard: requestSoftKeyboard);
  }

  showChatOptions(String id) async {
    onPressVoiceCall() => bind.sessionRequestVoiceCall(sessionId: sessionId);
    onPressEndVoiceCall() => bind.sessionCloseVoiceCall(sessionId: sessionId);

    makeTextMenu(String label, Widget icon, VoidCallback onPressed,
            {TextStyle? labelStyle}) =>
        TTextMenu(
          child: Text(translate(label), style: labelStyle),
          trailingIcon: Transform.scale(
            scale: (isDesktop || isWebDesktop) ? 0.8 : 1,
            child: IgnorePointer(
              child: IconButton(
                onPressed: null,
                icon: icon,
              ),
            ),
          ),
          onPressed: onPressed,
        );

    final isInVoice = [
      VoiceCallStatus.waitingForResponse,
      VoiceCallStatus.connected
    ].contains(gFFI.chatModel.voiceCallStatus.value);
    if (!isInVoice &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarVoiceCall) == 'Y') {
      onPressedTextChat(id);
      return;
    }
    final menus = [
      makeTextMenu('Text chat', Icon(Icons.message, color: MyTheme.accent),
          () => onPressedTextChat(widget.id)),
      isInVoice
          ? makeTextMenu(
              'End voice call',
              SvgPicture.asset(
                'assets/call_wait.svg',
                colorFilter:
                    ColorFilter.mode(Colors.redAccent, BlendMode.srcIn),
              ),
              onPressEndVoiceCall,
              labelStyle: TextStyle(color: Colors.redAccent))
          : makeTextMenu(
              'Voice call',
              SvgPicture.asset(
                'assets/call_wait.svg',
                colorFilter: ColorFilter.mode(MyTheme.accent, BlendMode.srcIn),
              ),
              onPressVoiceCall),
    ];

    final menuItems = menus
        .asMap()
        .entries
        .map((e) => PopupMenuItem<int>(child: e.value.getChild(), value: e.key))
        .toList();
    Future.delayed(Duration.zero, () async {
      final size = MediaQuery.of(context).size;
      final x = 120.0;
      final y = size.height;
      var index = await showMenu(
        context: context,
        position: RelativeRect.fromLTRB(x, y, x, y),
        items: menuItems,
        elevation: 8,
      );
      if (index != null && index < menus.length) {
        menus[index].onPressed?.call();
      }
    });
  }

  /// aka changeTouchMode
  BottomAppBar getGestureHelp() {
    return BottomAppBar(
        child: SingleChildScrollView(
            controller: ScrollController(),
            padding: EdgeInsets.symmetric(vertical: 10),
            child: GestureHelp(
              touchMode: gFFI.ffiModel.touchMode,
              onTouchModeChange: (t) {
                gFFI.ffiModel.toggleTouchMode();
                final v = gFFI.ffiModel.touchMode ? 'Y' : 'N';
                bind.mainSetLocalOption(key: kOptionTouchMode, value: v);
              },
              virtualMouseMode: gFFI.ffiModel.virtualMouseMode,
              inputModel: gFFI.inputModel,
            )));
  }

  // * Currently mobile does not enable map mode
  // void changePhysicalKeyboardInputMode() async {
  //   var current = await bind.sessionGetKeyboardMode(id: widget.id) ?? "legacy";
  //   gFFI.dialogManager.show((setState, close) {
  //     void setMode(String? v) async {
  //       await bind.sessionSetKeyboardMode(id: widget.id, value: v ?? "");
  //       setState(() => current = v ?? '');
  //       Future.delayed(Duration(milliseconds: 300), close);
  //     }
  //
  //     return CustomAlertDialog(
  //         title: Text(translate('Physical Keyboard Input Mode')),
  //         content: Column(mainAxisSize: MainAxisSize.min, children: [
  //           getRadio('Legacy mode', 'legacy', current, setMode),
  //           getRadio('Map mode', 'map', current, setMode),
  //         ]));
  //   }, clickMaskDismiss: true);
  // }
}

class KeyHelpTools extends StatefulWidget {
  final bool keyboardIsVisible;
  final bool showGestureHelp;

  /// need to show by external request, etc [keyboardIsVisible] or [changeTouchMode]
  bool get requestShow => keyboardIsVisible || showGestureHelp;

  KeyHelpTools(
      {required this.keyboardIsVisible, required this.showGestureHelp});

  @override
  State<KeyHelpTools> createState() => _KeyHelpToolsState();
}

class _KeyHelpToolsState extends State<KeyHelpTools> {
  var _more = true;
  var _fn = false;
  var _pin = false;
  final _keyboardVisibilityController = KeyboardVisibilityController();
  final _key = GlobalKey();

  InputModel get inputModel => gFFI.inputModel;

  Widget wrap(String text, void Function() onPressed,
      {bool? active, IconData? icon}) {
    return TextButton(
        style: TextButton.styleFrom(
          minimumSize: Size(0, 0),
          padding: EdgeInsets.symmetric(vertical: 10, horizontal: 9.75),
          //adds padding inside the button
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          //limits the touch area to the button area
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5.0),
          ),
          backgroundColor: active == true ? MyTheme.accent80 : null,
        ),
        child: icon != null
            ? Icon(icon, size: 14, color: Colors.white)
            : Text(translate(text),
                style: TextStyle(color: Colors.white, fontSize: 11)),
        onPressed: onPressed);
  }

  _updateRect() {
    RenderObject? renderObject = _key.currentContext?.findRenderObject();
    if (renderObject == null) {
      return;
    }
    if (renderObject is RenderBox) {
      final size = renderObject.size;
      Offset pos = renderObject.localToGlobal(Offset.zero);
      gFFI.cursorModel.keyHelpToolsVisibilityChanged(
          Rect.fromLTWH(pos.dx, pos.dy, size.width, size.height),
          widget.keyboardIsVisible);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = HardwareKeyboard.instance;
    // Keep touch selections visible without physical modifiers opening the bar.
    final hasTouchModifier = (inputModel.ctrl && !keyboard.isControlPressed) ||
        (inputModel.alt && !keyboard.isAltPressed) ||
        (inputModel.shift && !keyboard.isShiftPressed) ||
        (inputModel.command && !keyboard.isMetaPressed);
    if (!_pin && !hasTouchModifier && !widget.requestShow) {
      gFFI.cursorModel
          .keyHelpToolsVisibilityChanged(null, widget.keyboardIsVisible);
      return Offstage();
    }
    final size = MediaQuery.of(context).size;

    final pi = gFFI.ffiModel.pi;
    final isMac = pi.platform == kPeerPlatformMacOS;
    final isWin = pi.platform == kPeerPlatformWindows;
    final isLinux = pi.platform == kPeerPlatformLinux;
    final modifiers = <Widget>[
      wrap('Ctrl ', () {
        setState(() => inputModel.ctrl = !inputModel.ctrl);
      }, active: inputModel.ctrl),
      wrap(' Alt ', () {
        setState(() => inputModel.alt = !inputModel.alt);
      }, active: inputModel.alt),
      wrap('Shift', () {
        setState(() => inputModel.shift = !inputModel.shift);
      }, active: inputModel.shift),
      wrap(isMac ? ' Cmd ' : ' Win ', () {
        setState(() => inputModel.command = !inputModel.command);
      }, active: inputModel.command),
    ];
    final keys = <Widget>[
      wrap(
          ' Fn ',
          () => setState(
                () {
                  _fn = !_fn;
                  if (_fn) {
                    _more = false;
                  }
                },
              ),
          active: _fn),
      wrap(
          '',
          () => setState(
                () => _pin = !_pin,
              ),
          active: _pin,
          icon: Icons.push_pin),
      wrap(
          ' ... ',
          () => setState(
                () {
                  _more = !_more;
                  if (_more) {
                    _fn = false;
                  }
                },
              ),
          active: _more),
    ];
    final fn = <Widget>[
      SizedBox(width: 9999),
    ];
    for (var i = 1; i <= 12; ++i) {
      final name = 'F$i';
      fn.add(wrap(name, () {
        inputModel.inputKey('VK_$name');
      }));
    }
    final more = <Widget>[
      SizedBox(width: 9999),
      wrap('Esc', () {
        inputModel.inputKey('VK_ESCAPE');
      }),
      wrap('Tab', () {
        inputModel.inputKey('VK_TAB');
      }),
      wrap('Home', () {
        inputModel.inputKey('VK_HOME');
      }),
      wrap('End', () {
        inputModel.inputKey('VK_END');
      }),
      wrap('Ins', () {
        inputModel.inputKey('VK_INSERT');
      }),
      wrap('Del', () {
        inputModel.inputKey('VK_DELETE');
      }),
      wrap('PgUp', () {
        inputModel.inputKey('VK_PRIOR');
      }),
      wrap('PgDn', () {
        inputModel.inputKey('VK_NEXT');
      }),
      // to-do: support PrtScr on Mac
      if (isWin || isLinux)
        wrap('PrtScr', () {
          inputModel.inputKey('VK_SNAPSHOT');
        }),
      if (isWin || isLinux)
        wrap('ScrollLock', () {
          inputModel.inputKey('VK_SCROLL');
        }),
      if (isWin || isLinux)
        wrap('Pause', () {
          inputModel.inputKey('VK_PAUSE');
        }),
      if (isWin || isLinux)
        // Maybe it's better to call it "Menu"
        // https://en.wikipedia.org/wiki/Menu_key
        wrap('Menu', () {
          inputModel.inputKey('Apps');
        }),
      wrap('Enter', () {
        inputModel.inputKey('VK_ENTER');
      }),
      SizedBox(width: 9999),
      wrap('', () {
        inputModel.inputKey('VK_LEFT');
      }, icon: Icons.keyboard_arrow_left),
      wrap('', () {
        inputModel.inputKey('VK_UP');
      }, icon: Icons.keyboard_arrow_up),
      wrap('', () {
        inputModel.inputKey('VK_DOWN');
      }, icon: Icons.keyboard_arrow_down),
      wrap('', () {
        inputModel.inputKey('VK_RIGHT');
      }, icon: Icons.keyboard_arrow_right),
      wrap(isMac ? 'Cmd+C' : 'Ctrl+C', () {
        sendPrompt(isMac, 'VK_C');
      }),
      wrap(isMac ? 'Cmd+V' : 'Ctrl+V', () {
        sendPrompt(isMac, 'VK_V');
      }),
      wrap(isMac ? 'Cmd+S' : 'Ctrl+S', () {
        sendPrompt(isMac, 'VK_S');
      }),
    ];
    final space = size.width > 320 ? 4.0 : 2.0;
    // 500 ms is long enough for this widget to be built!
    Future.delayed(Duration(milliseconds: 500), () {
      _updateRect();
    });
    return Container(
        key: _key,
        color: Color(0xAA000000),
        padding: EdgeInsets.only(
            top: _keyboardVisibilityController.isVisible ? 24 : 4, bottom: 8),
        child: Wrap(
          spacing: space,
          runSpacing: space,
          children: <Widget>[SizedBox(width: 9999)] +
              modifiers +
              keys +
              (_fn ? fn : []) +
              (_more ? more : []),
        ));
  }
}

class ImagePaint extends StatelessWidget {
  final FfiModel ffiModel;
  ImagePaint({Key? key, required this.ffiModel}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<ImageModel>(context);
    final c = Provider.of<CanvasModel>(context);
    var s = c.scale;
    if (ffiModel.isPeerLinux) {
      final displays = ffiModel.pi.getCurDisplays();
      if (displays.isNotEmpty) {
        s = s / displays[0].scale;
      }
    }
    final adjust = c.getAdjustY();
    final img = m.image;
    double drawScale = s;
    double drawX = s == 0 ? 0 : c.x / s;
    double drawY = s == 0 ? 0 : (c.y + adjust) / s;
    if (isIOS && img != null && c.size.width > 0 && c.size.height > 0) {
      final dw = c.getDisplayWidth();
      final dh = c.getDisplayHeight();
      final mismatch =
          (img.width - dw).abs() > 16 || (img.height - dh).abs() > 16;
      if (mismatch && c.viewStyle.style == kRemoteViewStyleAdaptive) {
        final fitH =
            (c.size.height - c.getYoseiDockBandHeight()).clamp(1.0, 10000.0);
        final s1 = c.size.width / img.width;
        final s2 = fitH / img.height;
        drawScale = s1 < s2 ? s1 : s2;
        if (drawScale > 0) {
          drawX = ((c.size.width - img.width * drawScale) / 2) / drawScale;
          drawY = adjust / drawScale;
        }
      }
    }
    return SizedBox.expand(
      child: CustomPaint(
        painter: ImagePainter(
            image: img, x: drawX, y: drawY, scale: drawScale),
      ),
    );
  }
}

class CursorPaint extends StatelessWidget {
  late final String id;
  CursorPaint(this.id);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<CursorModel>(context);
    final c = Provider.of<CanvasModel>(context);
    final ffiModel = Provider.of<FfiModel>(context);
    final s = c.scale;
    double hotx = m.hotx;
    double hoty = m.hoty;
    var image = m.image;
    if (image == null) {
      if (preDefaultCursor.image != null) {
        image = preDefaultCursor.image;
        hotx = preDefaultCursor.image!.width / 2;
        hoty = preDefaultCursor.image!.height / 2;
      }
    }
    if (preForbiddenCursor.image != null &&
        !ffiModel.viewOnly &&
        !ffiModel.keyboard &&
        !ShowRemoteCursorState.find(id).value) {
      image = preForbiddenCursor.image;
      hotx = preForbiddenCursor.image!.width / 2;
      hoty = preForbiddenCursor.image!.height / 2;
    }
    if (image == null) {
      return Offstage();
    }

    final minSize = 12.0;
    double mins =
        minSize / (image.width > image.height ? image.width : image.height);
    double factor = 1.0;
    if (s < mins) {
      factor = s / mins;
    }
    final s2 = s < mins ? mins : s;
    final adjust = c.getAdjustY();
    return CustomPaint(
      painter: ImagePainter(
          image: image,
          x: (m.x - hotx) * factor + c.x / s2,
          y: (m.y - hoty) * factor + (c.y + adjust) / s2,
          scale: s2),
    );
  }
}

void showOptions(
    BuildContext context, String id, OverlayDialogManager dialogManager) async {
  var displays = <Widget>[];
  final pi = gFFI.ffiModel.pi;
  final image = gFFI.ffiModel.getConnectionImageText();
  if (image != null) {
    displays.add(Padding(padding: const EdgeInsets.only(top: 8), child: image));
  }
  final privacyModeState = PrivacyModeState.find(id);
  if (pi.displays.length > 1 &&
      pi.currentDisplay != kAllDisplayValue &&
      (privacyModeState.isEmpty ||
          allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value))) {
    final cur = pi.currentDisplay;
    final children = <Widget>[];
    final isDarkTheme = isIOS || MyTheme.currentThemeMode() == ThemeMode.dark;
    final numColorSelected = Colors.white;
    final numColorUnselected = isDarkTheme ? Colors.grey : Colors.black87;
    // We can't use `Theme.of(context).primaryColor` here, the color is:
    // - light theme: 0xff2196f3 (Colors.blue)
    // - dark theme: 0xff212121 (the canvas color?)
    final numBgSelected =
        Theme.of(context).colorScheme.primary.withOpacity(0.6);
    for (var i = 0; i < pi.displays.length; ++i) {
      children.add(InkWell(
          onTap: () {
            if (i == cur) return;
            openMonitorInTheSameTab(i, gFFI, pi);
            gFFI.dialogManager.dismissAll();
          },
          child: Ink(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).hintColor),
                  borderRadius: BorderRadius.circular(2),
                  color: i == cur ? numBgSelected : null),
              child: Center(
                  child: Text((i + 1).toString(),
                      style: TextStyle(
                          color:
                              i == cur ? numColorSelected : numColorUnselected,
                          fontWeight: FontWeight.bold))))));
    }
    displays.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: children,
        )));
  }
  if (displays.isNotEmpty) {
    displays.add(Divider(color: isIOS ? YoseiColors.border : MyTheme.border));
  }

  List<TRadioMenu<String>> viewStyleRadios =
      await toolbarViewStyle(context, id, gFFI);
  List<TRadioMenu<String>> imageQualityRadios =
      await toolbarImageQuality(context, id, gFFI);
  List<TRadioMenu<String>> codecRadios = await toolbarCodec(context, id, gFFI);
  List<TToggleMenu> cursorToggles = await toolbarCursor(context, id, gFFI);
  List<TToggleMenu> displayToggles =
      await toolbarDisplayToggle(context, id, gFFI);
  if (isMobile) {
    displayToggles.insert(
        0,
        TToggleMenu(
            child: Text(translate('Lock canvas')),
            value: gFFI.canvasModel.locked,
            onChanged: (value) => gFFI.canvasModel.setLocked(value == true)));
  }

  List<TToggleMenu> privacyModeList = [];
  if ((gFFI.ffiModel.pi.features.privacyMode && gFFI.ffiModel.keyboard) ||
      privacyModeState.isNotEmpty) {
    privacyModeList = toolbarPrivacyMode(privacyModeState, context, id, gFFI);
    if (privacyModeList.length == 1) {
      displayToggles.add(privacyModeList[0]);
    }
  }

  dialogManager.show((setState, close, context) {
    var viewStyle =
        (viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : '').obs;
    var imageQuality =
        (imageQualityRadios.isNotEmpty ? imageQualityRadios[0].groupValue : '')
            .obs;
    var codec = (codecRadios.isNotEmpty ? codecRadios[0].groupValue : '').obs;
    final radios = [
      for (var e in viewStyleRadios)
        Obx(() => getRadio<String>(
            e.child,
            e.value,
            viewStyle.value,
            e.onChanged != null
                ? (v) {
                    e.onChanged?.call(v);
                    if (v != null) viewStyle.value = v;
                  }
                : null)),
      // Show custom scale controls when custom view style is selected
      Obx(() => viewStyle.value == kRemoteViewStyleCustom
          ? MobileCustomScaleControls(ffi: gFFI)
          : const SizedBox.shrink()),
      Divider(color: isIOS ? YoseiColors.border : MyTheme.border),
      for (var e in imageQualityRadios)
        Obx(() => getRadio<String>(
            e.child,
            e.value,
            imageQuality.value,
            e.onChanged != null
                ? (v) {
                    e.onChanged?.call(v);
                    if (v != null) imageQuality.value = v;
                  }
                : null)),
      Divider(color: isIOS ? YoseiColors.border : MyTheme.border),
      for (var e in codecRadios)
        Obx(() => getRadio<String>(
            e.child,
            e.value,
            codec.value,
            e.onChanged != null
                ? (v) {
                    e.onChanged?.call(v);
                    if (v != null) codec.value = v;
                  }
                : null)),
      if (codecRadios.isNotEmpty) Divider(color: isIOS ? YoseiColors.border : MyTheme.border),
    ];
    final rxCursorToggleValues = cursorToggles.map((e) => e.value.obs).toList();
    final cursorTogglesList = cursorToggles
        .asMap()
        .entries
        .map((e) => Obx(() => CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            value: rxCursorToggleValues[e.key].value,
            onChanged: e.value.onChanged != null
                ? (v) {
                    e.value.onChanged?.call(v);
                    if (v != null) rxCursorToggleValues[e.key].value = v;
                  }
                : null,
            title: e.value.child)))
        .toList();

    final rxToggleValues = displayToggles.map((e) => e.value.obs).toList();
    final displayTogglesList = displayToggles
        .asMap()
        .entries
        .map((e) => Obx(() => CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            value: rxToggleValues[e.key].value,
            onChanged: e.value.onChanged != null
                ? (v) {
                    e.value.onChanged?.call(v);
                    if (v != null) rxToggleValues[e.key].value = v;
                  }
                : null,
            title: e.value.child)))
        .toList();
    final toggles = [
      ...cursorTogglesList,
      if (cursorToggles.isNotEmpty) Divider(color: isIOS ? YoseiColors.border : MyTheme.border),
      ...displayTogglesList,
    ];

    Widget privacyModeWidget = Offstage();
    if (privacyModeList.length > 1) {
      privacyModeWidget = ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: Text(translate('Privacy mode')),
        onTap: () => setPrivacyModeDialog(
            dialogManager, privacyModeList, privacyModeState),
      );
    }

    var popupDialogMenus = List<Widget>.empty(growable: true);
    final resolution = getResolutionMenu(gFFI, id);
    if (resolution != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: resolution.child,
        onTap: () {
          close();
          resolution.onPressed?.call();
        },
      ));
    }
    final virtualDisplayMenu = getVirtualDisplayMenu(gFFI, id);
    if (virtualDisplayMenu != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: virtualDisplayMenu.child,
        onTap: () {
          close();
          virtualDisplayMenu.onPressed?.call();
        },
      ));
    }
    if (popupDialogMenus.isNotEmpty) {
      popupDialogMenus.add(Divider(color: isIOS ? YoseiColors.border : MyTheme.border));
    }

    return CustomAlertDialog(
      content: Column(
          mainAxisSize: MainAxisSize.min,
          children: displays +
              radios +
              popupDialogMenus +
              toggles +
              [privacyModeWidget]),
    );
  }, clickMaskDismiss: true, backDismiss: true).then((value) {
    _disableAndroidSoftKeyboard();
  });
}

TTextMenu? getVirtualDisplayMenu(FFI ffi, String id) {
  if (!showVirtualDisplayMenu(ffi)) {
    return null;
  }
  return TTextMenu(
    child: Text(translate("Virtual display")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = getVirtualDisplayMenuChildren(ffi, id, close);
        return CustomAlertDialog(
          title: Text(translate('Virtual display')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        _disableAndroidSoftKeyboard();
      });
    },
  );
}

TTextMenu? getResolutionMenu(FFI ffi, String id) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final resolutions = pi.resolutions;
  final display = pi.tryGetDisplayIfNotAllDisplay(display: pi.currentDisplay);

  final visible =
      ffiModel.keyboard && (resolutions.length > 1) && display != null;
  if (!visible) return null;

  return TTextMenu(
    child: Text(translate("Resolution")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = resolutions
            .map((e) => getRadio<String>(
                  Text('${e.width}x${e.height}'),
                  '${e.width}x${e.height}',
                  '${display.width}x${display.height}',
                  (value) {
                    close();
                    bind.sessionChangeResolution(
                      sessionId: ffi.sessionId,
                      display: pi.currentDisplay,
                      width: e.width,
                      height: e.height,
                    );
                  },
                ))
            .toList();
        return CustomAlertDialog(
          title: Text(translate('Resolution')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        _disableAndroidSoftKeyboard();
      });
    },
  );
}

void sendPrompt(bool isMac, String key) {
  final old = isMac ? gFFI.inputModel.command : gFFI.inputModel.ctrl;
  if (isMac) {
    gFFI.inputModel.command = true;
  } else {
    gFFI.inputModel.ctrl = true;
  }
  gFFI.inputModel.inputKey(key);
  if (isMac) {
    gFFI.inputModel.command = old;
  } else {
    gFFI.inputModel.ctrl = old;
  }
}

class FABLocation extends FloatingActionButtonLocation {
  FloatingActionButtonLocation location;
  double offsetX;
  double offsetY;
  FABLocation(this.location, this.offsetX, this.offsetY);

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final offset = location.getOffset(scaffoldGeometry);
    return Offset(offset.dx + offsetX, offset.dy + offsetY);
  }
}
