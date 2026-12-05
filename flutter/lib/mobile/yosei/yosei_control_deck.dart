import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import 'yosei_display_helper.dart';
import 'yosei_gestures.dart';
import 'yosei_theme.dart';

enum _MacKeyPage { abc, symbols }

enum YoseiModState { off, armed, locked }

/// Nimvo-inspired resizable Liquid Glass bottom Control Deck for YoseiDesk iOS.
///
/// Houses three ergonomic modes directly under the user's thumb while leaving
/// the top status bar and upper Mac viewport 100% uncluttered:
///   - [YoseiDeckMode.collapsed] : sleek floating capsule above the home bar
///   - [YoseiDeckMode.trackpad]  : dedicated multi-touch Mac trackpad surface
///   - [YoseiDeckMode.keyboard]  : full 5-row custom Mac keyboard (ABC + #+=)
class YoseiControlDeck extends StatefulWidget {
  final YoseiSafeLayout layout;
  final YoseiDeckMode mode;
  final double expandedHeight;
  final FFI ffi;
  final SessionID sessionId;
  final bool virtualDisplayActive;
  final List<MacAppItem> apps;
  final bool appsLoading;
  final ValueChanged<YoseiDeckMode> onModeChanged;
  final ValueChanged<double> onLiveHeightChanged;
  final ValueChanged<double> onHeightCommitted;
  final VoidCallback onOpenSystemKeyboard;
  final VoidCallback onDismissSystemKeyboard;
  final YoseiModState sysCtrlState;
  final YoseiModState sysAltState;
  final YoseiModState sysCmdState;
  final YoseiModState sysShiftState;
  final ValueChanged<String> onToggleSystemModifier;
  final VoidCallback onConsumeArmedSystemModifiers;
  final VoidCallback onOpenScreens;
  final VoidCallback onOpenActions;
  final VoidCallback onFillWindow;
  final VoidCallback onSpotlight;
  final void Function(MacAppItem app) onSelectApp;
  final VoidCallback onRemotePointerClick;

  const YoseiControlDeck({
    super.key,
    required this.layout,
    required this.mode,
    required this.expandedHeight,
    required this.ffi,
    required this.sessionId,
    required this.virtualDisplayActive,
    required this.apps,
    required this.appsLoading,
    required this.onModeChanged,
    required this.onLiveHeightChanged,
    required this.onHeightCommitted,
    required this.onOpenSystemKeyboard,
    required this.onDismissSystemKeyboard,
    required this.sysCtrlState,
    required this.sysAltState,
    required this.sysCmdState,
    required this.sysShiftState,
    required this.onToggleSystemModifier,
    required this.onConsumeArmedSystemModifiers,
    required this.onOpenScreens,
    required this.onOpenActions,
    required this.onFillWindow,
    required this.onSpotlight,
    required this.onSelectApp,
    required this.onRemotePointerClick,
  });

  @override
  State<YoseiControlDeck> createState() => _YoseiControlDeckState();
}

class _YoseiControlDeckState extends State<YoseiControlDeck> {
  _MacKeyPage _keyPage = _MacKeyPage.abc;
  YoseiDeckMode _lastExpandedMode = YoseiDeckMode.trackpad;
  double? _dragHeight;
  bool _showSysFnRow = false;

  @override
  void didUpdateWidget(covariant YoseiControlDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode == YoseiDeckMode.trackpad ||
        widget.mode == YoseiDeckMode.keyboard) {
      _lastExpandedMode = widget.mode;
    }
  }

  void _handleGrabberDragStart(DragStartDetails details) {
    _dragHeight = widget.layout.deckCardHeight;
  }

  void _handleGrabberDragUpdate(DragUpdateDetails details) {
    final mq = MediaQuery.of(context);
    final minH = YoseiSafeLayout.minExpandedDeckHeight(mq);
    final maxH = YoseiSafeLayout.maxExpandedDeckHeight(mq);
    final current = _dragHeight ?? widget.layout.deckCardHeight;
    final next = (current - details.delta.dy).clamp(minH - 72.0, maxH);
    _dragHeight = next;
    widget.onLiveHeightChanged(next.clamp(minH, maxH));
  }

  void _handleGrabberDragEnd(DragEndDetails details) {
    final mq = MediaQuery.of(context);
    final minH = YoseiSafeLayout.minExpandedDeckHeight(mq);
    final maxH = YoseiSafeLayout.maxExpandedDeckHeight(mq);
    final vy = details.primaryVelocity ?? 0.0;
    final h = _dragHeight ?? widget.layout.deckCardHeight;
    _dragHeight = null;

    if (vy > 480.0 || h < minH - 36.0) {
      HapticFeedback.lightImpact();
      widget.onModeChanged(YoseiDeckMode.collapsed);
      return;
    }
    final clamped = h.clamp(minH, maxH);
    widget.onHeightCommitted(clamped);
  }

  Widget _toolbarIconButton({
    required IconData icon,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    bool active = false,
    bool accentDot = false,
    String? tooltip,
  }) {
    final child = Material(
      color: Colors.transparent,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        onLongPress: onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                onLongPress();
              },
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: active
                ? YoseiColors.bronze.withOpacity(0.24)
                : Colors.white.withOpacity(0.065),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? YoseiColors.bronze.withOpacity(0.65)
                  : Colors.white.withOpacity(0.08),
              width: 0.75,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                icon,
                size: 16.5,
                color: active
                    ? const Color(0xFFF6CFA3)
                    : YoseiColors.textPrimary.withOpacity(0.9),
              ),
              if (accentDot)
                Positioned(
                  right: 5,
                  top: 5,
                  child: Container(
                    width: 5.5,
                    height: 5.5,
                    decoration: const BoxDecoration(
                      color: YoseiColors.bronze,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip, child: child);
    }
    return child;
  }

  Widget _buildAppIconTile(MacAppItem app, {double size = 28}) {
    final bytes = app.iconBytes;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(9),
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onSelectApp(app);
          },
          child: SizedBox(
            width: size + 4,
            height: size + 6,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7.5),
                    color: Colors.white.withOpacity(0.06),
                    border: app.active
                        ? Border.all(
                            color: YoseiColors.bronze.withOpacity(0.85),
                            width: 1.2,
                          )
                        : null,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: bytes != null && bytes.isNotEmpty
                      ? Image.memory(
                          bytes,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                        )
                      : Center(
                          child: Text(
                            app.name.isNotEmpty
                                ? app.name[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              color: YoseiColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 2),
                Container(
                  width: app.active ? 10 : (app.running ? 4 : 0),
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: app.active
                        ? YoseiColors.bronze
                        : Colors.white.withOpacity(0.45),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLayoutSwitcherPill({bool isSystemKb = false}) {
    final label = isSystemKb
        ? 'iOS'
        : (widget.mode == YoseiDeckMode.trackpad
            ? 'Pad'
            : (_keyPage == _MacKeyPage.abc ? 'Mac' : '#+='));

    return PopupMenuButton<String>(
      tooltip: 'Input Mode',
      color: const Color(0xFF1A1E2A),
      elevation: 12,
      offset: const Offset(0, -210),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withOpacity(0.14), width: 0.8),
      ),
      onSelected: (val) {
        HapticFeedback.selectionClick();
        switch (val) {
          case 'ios':
            widget.onOpenSystemKeyboard();
            break;
          case 'pad':
            widget.onModeChanged(YoseiDeckMode.trackpad);
            break;
          case 'abc':
            setState(() => _keyPage = _MacKeyPage.abc);
            widget.onModeChanged(YoseiDeckMode.keyboard);
            break;
          case 'sym':
            setState(() => _keyPage = _MacKeyPage.symbols);
            widget.onModeChanged(YoseiDeckMode.keyboard);
            break;
          case 'collapse':
            widget.onModeChanged(YoseiDeckMode.collapsed);
            break;
        }
      },
      itemBuilder: (ctx) => [
        _menuRow('ios', Icons.keyboard_rounded, 'iOS Keyboard',
            selected: isSystemKb),
        _menuRow('pad', Icons.touch_app_rounded, 'Thumb Trackpad',
            selected: !isSystemKb && widget.mode == YoseiDeckMode.trackpad),
        const PopupMenuDivider(height: 8),
        _menuRow('abc', Icons.keyboard_alt_outlined, 'Mac Keys (ABC)',
            selected: !isSystemKb &&
                widget.mode == YoseiDeckMode.keyboard &&
                _keyPage == _MacKeyPage.abc),
        _menuRow('sym', Icons.code_rounded, 'Symbols & F-Keys (#+=)',
            selected: !isSystemKb &&
                widget.mode == YoseiDeckMode.keyboard &&
                _keyPage == _MacKeyPage.symbols),
        const PopupMenuDivider(height: 8),
        _menuRow('collapse', Icons.keyboard_arrow_down_rounded, 'Collapse Deck'),
      ],
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.085),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Colors.white.withOpacity(0.10),
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: YoseiColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: YoseiColors.textPrimary.withOpacity(0.7),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuRow(
    String value,
    IconData icon,
    String title, {
    bool selected = false,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(
            icon,
            size: 17,
            color: selected ? YoseiColors.bronze : YoseiColors.textPrimary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: selected ? YoseiColors.bronze : YoseiColors.textPrimary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (selected)
            const Icon(Icons.check_rounded, size: 16, color: YoseiColors.bronze),
        ],
      ),
    );
  }

  Widget _buildCollapsedBar() {
    final layout = widget.layout;
    return Positioned(
      left: layout.leftInset,
      right: layout.rightInset,
      bottom: layout.deckBottomPadding,
      height: layout.deckCardHeight,
      child: GestureDetector(
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0.0) < -180.0) {
            HapticFeedback.lightImpact();
            widget.onModeChanged(_lastExpandedMode);
          }
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: const Color(0xEB151822),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.white.withOpacity(0.13),
                  width: 0.85,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.38),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _toolbarIconButton(
                    icon: Icons.keyboard_rounded,
                    tooltip: 'iOS Keyboard',
                    onTap: widget.onOpenSystemKeyboard,
                  ),
                  const SizedBox(width: 5),
                  _toolbarIconButton(
                    icon: Icons.touch_app_rounded,
                    tooltip: 'Thumb Trackpad',
                    onTap: () => widget.onModeChanged(YoseiDeckMode.trackpad),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: widget.apps.isNotEmpty
                        ? ListView.builder(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: widget.apps.length,
                            itemBuilder: (_, idx) => _buildAppIconTile(
                              widget.apps[idx],
                              size: layout.isPortrait ? 28 : 24,
                            ),
                          )
                        : GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              widget.onModeChanged(_lastExpandedMode);
                            },
                            child: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 30,
                                    height: 3.5,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.28),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Swipe up for deck',
                                    style: TextStyle(
                                      color: YoseiColors.textSecondary
                                          .withOpacity(0.8),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 6),
                  _toolbarIconButton(
                    icon: Icons.desktop_mac_rounded,
                    accentDot: widget.virtualDisplayActive,
                    tooltip: 'Displays & Auto-Fit',
                    onTap: widget.onOpenScreens,
                  ),
                  const SizedBox(width: 5),
                  _toolbarIconButton(
                    icon: Icons.tune_rounded,
                    tooltip: 'Mac Controls & Disconnect',
                    onTap: widget.onOpenActions,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedDeck() {
    final layout = widget.layout;
    final isTrackpad = widget.mode != YoseiDeckMode.keyboard;

    return Positioned(
      left: layout.leftInset,
      right: layout.rightInset,
      bottom: layout.deckBottomPadding,
      height: layout.deckCardHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xF2141720),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Colors.white.withOpacity(0.13),
                width: 0.9,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.45),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              children: [
                // Draggable grabber handle (drag to resize, flick down to collapse).
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: _handleGrabberDragStart,
                  onVerticalDragUpdate: _handleGrabberDragUpdate,
                  onVerticalDragEnd: _handleGrabberDragEnd,
                  onDoubleTap: () {
                    HapticFeedback.lightImpact();
                    widget.onModeChanged(YoseiDeckMode.collapsed);
                  },
                  child: SizedBox(
                    height: 16,
                    width: double.infinity,
                    child: Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.28),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),

                // Unified Nimvo-style Deck Utility Toolbar.
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  child: SizedBox(
                    height: 36,
                    child: Row(
                      children: [
                        _buildLayoutSwitcherPill(),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.tune_rounded,
                          tooltip: 'Mac Controls & Disconnect',
                          onTap: widget.onOpenActions,
                        ),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.desktop_mac_rounded,
                          accentDot: widget.virtualDisplayActive,
                          tooltip: 'Displays & Virtual Fit',
                          onTap: widget.onOpenScreens,
                        ),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.crop_free_rounded,
                          tooltip: 'Fill Window (Hold for Spotlight)',
                          onTap: widget.onFillWindow,
                          onLongPress: widget.onSpotlight,
                        ),
                        const SizedBox(width: 5),
                        // Live Mac app shortcut strip right inside the toolbar.
                        Expanded(
                          child: widget.apps.isNotEmpty
                              ? ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  itemCount: widget.apps.length,
                                  itemBuilder: (_, idx) => _buildAppIconTile(
                                    widget.apps[idx],
                                    size: 27,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        const SizedBox(width: 5),
                        // Primary one-tap iOS Keyboard <-> Trackpad toggle.
                        _toolbarIconButton(
                          icon: isTrackpad
                              ? Icons.keyboard_rounded
                              : Icons.touch_app_rounded,
                          active: true,
                          tooltip: isTrackpad
                              ? 'Open iOS Keyboard'
                              : 'Switch to Thumb Trackpad',
                          onTap: () {
                            if (isTrackpad) {
                              widget.onOpenSystemKeyboard();
                            } else {
                              widget.onModeChanged(YoseiDeckMode.trackpad);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // Subtle hairline divider between toolbar and input surface.
                Container(
                  height: 0.75,
                  color: Colors.white.withOpacity(0.07),
                ),

                // Active Input Surface: Dedicated Thumb Trackpad OR Custom Mac Keys.
                Expanded(
                  child: isTrackpad
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
                          child: YoseiThumbTrackpad(
                            ffi: widget.ffi,
                            sessionId: widget.sessionId,
                            onPointerClick: widget.onRemotePointerClick,
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(5, 6, 5, 7),
                          child: YoseiCustomMacKeyboard(
                            sessionId: widget.sessionId,
                            inputModel: widget.ffi.inputModel,
                            page: _keyPage,
                            onTogglePage: () => setState(() {
                              _keyPage = _keyPage == _MacKeyPage.abc
                                  ? _MacKeyPage.symbols
                                  : _MacKeyPage.abc;
                            }),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sysKeyPill(
    String label,
    VoidCallback onTap, {
    IconData? icon,
    YoseiModState modState = YoseiModState.off,
    bool accent = false,
    double minWidth = 34,
  }) {
    final isModActive = modState != YoseiModState.off;
    final isLocked = modState == YoseiModState.locked;
    final Color bg;
    if (isLocked || accent) {
      bg = YoseiColors.bronze;
    } else if (isModActive) {
      bg = YoseiColors.bronze.withOpacity(0.28);
    } else {
      bg = const Color(0xFF3A3A3F);
    }
    final fg = (isLocked || accent)
        ? YoseiColors.primaryButtonFg
        : (isModActive ? const Color(0xFFF6CFA3) : YoseiColors.textPrimary);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2.2),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8.5),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(8.5),
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Container(
            constraints: BoxConstraints(minWidth: minWidth, minHeight: 30),
            padding: const EdgeInsets.symmetric(horizontal: 8.5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8.5),
              border: Border.all(
                color: isModActive
                    ? YoseiColors.bronze.withOpacity(0.8)
                    : Colors.white.withOpacity(0.10),
                width: 0.7,
              ),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                icon != null
                    ? Icon(icon, size: 15.5, color: fg)
                    : Text(
                        label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                        ),
                      ),
                if (isLocked)
                  Positioned(
                    top: -2,
                    right: -4,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: YoseiColors.primaryButtonFg.withOpacity(0.85),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _sendSysControlKey(String vkName) {
    widget.ffi.inputModel.inputKey(vkName);
    widget.onConsumeArmedSystemModifiers();
  }

  /// New Liquid Glass Split-Deck header card docked cleanly right above the
  /// native iOS keyboard, replacing the legacy 2-row modifier bar.
  Widget _buildSystemKeyboardHeaderBar() {
    final layout = widget.layout;
    final sid = widget.sessionId;

    return Positioned(
      left: layout.leftInset,
      right: layout.rightInset,
      bottom: layout.deckBottomPadding,
      height: layout.deckCardHeight,
      child: Focus(
        canRequestFocus: false,
        descendantsAreFocusable: false,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: BoxDecoration(
                color: const Color(0xF2161922),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: Colors.white.withOpacity(0.14),
                  width: 0.85,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.42),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Row 1: Unified Split-Deck utility toolbar + live Mac apps.
                  SizedBox(
                    height: 34,
                    child: Row(
                      children: [
                        _buildLayoutSwitcherPill(isSystemKb: true),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.tune_rounded,
                          tooltip: 'Mac Controls & Disconnect',
                          onTap: widget.onOpenActions,
                        ),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.desktop_mac_rounded,
                          accentDot: widget.virtualDisplayActive,
                          tooltip: 'Displays & Virtual Fit',
                          onTap: widget.onOpenScreens,
                        ),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.crop_free_rounded,
                          tooltip: 'Fill Window (Hold for Spotlight)',
                          onTap: widget.onFillWindow,
                          onLongPress: widget.onSpotlight,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: widget.apps.isNotEmpty
                              ? ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  itemCount: widget.apps.length,
                                  itemBuilder: (_, idx) => _buildAppIconTile(
                                    widget.apps[idx],
                                    size: 26,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        const SizedBox(width: 5),
                        // One-tap drop back to Thumb Trackpad.
                        _toolbarIconButton(
                          icon: Icons.touch_app_rounded,
                          active: true,
                          tooltip: 'Switch to Thumb Trackpad',
                          onTap: () =>
                              widget.onModeChanged(YoseiDeckMode.trackpad),
                        ),
                        const SizedBox(width: 5),
                        _toolbarIconButton(
                          icon: Icons.keyboard_hide_rounded,
                          tooltip: 'Hide Keyboard',
                          onTap: widget.onDismissSystemKeyboard,
                        ),
                      ],
                    ),
                  ),
                  if (layout.isPortrait) ...[
                    const SizedBox(height: 5),
                    // Row 2: Slim iOS-native-style Mac modifiers, arrows & shortcuts.
                    SizedBox(
                      height: 31,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        child: Row(
                          children: _showSysFnRow
                              ? [
                                  _sysKeyPill(
                                    'fn',
                                    () => setState(() => _showSysFnRow = false),
                                    accent: true,
                                  ),
                                  for (var i = 1; i <= 12; i++)
                                    _sysKeyPill(
                                      'F$i',
                                      () => _sendSysControlKey('VK_F$i'),
                                    ),
                                ]
                              : [
                                  _sysKeyPill(
                                    'esc',
                                    () => _sendSysControlKey('VK_ESCAPE'),
                                  ),
                                  _sysKeyPill(
                                    'tab',
                                    () => _sendSysControlKey('VK_TAB'),
                                  ),
                                  _sysKeyPill(
                                    '⌃',
                                    () =>
                                        widget.onToggleSystemModifier('ctrl'),
                                    modState: widget.sysCtrlState,
                                  ),
                                  _sysKeyPill(
                                    '⌥',
                                    () => widget.onToggleSystemModifier('alt'),
                                    modState: widget.sysAltState,
                                  ),
                                  _sysKeyPill(
                                    '⌘',
                                    () => widget.onToggleSystemModifier('cmd'),
                                    modState: widget.sysCmdState,
                                  ),
                                  _sysKeyPill(
                                    '⇧',
                                    () =>
                                        widget.onToggleSystemModifier('shift'),
                                    modState: widget.sysShiftState,
                                  ),
                                  _sysKeyPill(
                                    '',
                                    () => _sendSysControlKey('VK_LEFT'),
                                    icon: Icons.keyboard_arrow_left_rounded,
                                    minWidth: 32,
                                  ),
                                  _sysKeyPill(
                                    '',
                                    () => _sendSysControlKey('VK_UP'),
                                    icon: Icons.keyboard_arrow_up_rounded,
                                    minWidth: 32,
                                  ),
                                  _sysKeyPill(
                                    '',
                                    () => _sendSysControlKey('VK_DOWN'),
                                    icon: Icons.keyboard_arrow_down_rounded,
                                    minWidth: 32,
                                  ),
                                  _sysKeyPill(
                                    '',
                                    () => _sendSysControlKey('VK_RIGHT'),
                                    icon: Icons.keyboard_arrow_right_rounded,
                                    minWidth: 32,
                                  ),
                                  _sysKeyPill(
                                    '⌘␣',
                                    () => sendMacShortcut(
                                      sid,
                                      'VK_SPACE',
                                      command: true,
                                    ),
                                  ),
                                  _sysKeyPill(
                                    '⌘C',
                                    () => sendMacShortcut(
                                      sid,
                                      'VK_C',
                                      command: true,
                                    ),
                                  ),
                                  _sysKeyPill(
                                    '⌘V',
                                    () => sendMacShortcut(
                                      sid,
                                      'VK_V',
                                      command: true,
                                    ),
                                  ),
                                  _sysKeyPill(
                                    '⌘Z',
                                    () => sendMacShortcut(
                                      sid,
                                      'VK_Z',
                                      command: true,
                                    ),
                                  ),
                                  _sysKeyPill(
                                    'del',
                                    () => _sendSysControlKey('VK_DELETE'),
                                  ),
                                  _sysKeyPill(
                                    'fn',
                                    () => setState(() => _showSysFnRow = true),
                                  ),
                                ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.layout.isSystemKeyboardVisible) {
      return _buildSystemKeyboardHeaderBar();
    }
    if (widget.mode == YoseiDeckMode.collapsed) {
      return _buildCollapsedBar();
    }
    // While native iOS keyboard is still sliding up (kb <= 20), keep the Trackpad
    // deck rendered beneath it so UIKit's keyboard glides smoothly over the pad.
    return _buildExpandedDeck();
  }
}

/// Dedicated multi-touch Mac trackpad inside the Split-Deck so your thumb never
/// blocks the Mac desktop above it.
///
/// Supported gestures:
///   - 1-finger slide          : accelerated relative Mac cursor movement
///   - 1-finger tap / 2x tap   : left click / double click
///   - Hold 1 finger (360ms)   : lock-to-drag (blue ring glow; tap to release)
///   - 2-finger tap            : right click
///   - 2-finger slide          : smooth 2D macOS trackpad scroll with inertia
///   - 3-finger swipe L / R    : Previous / Next Space (Ctrl + Left / Right)
///   - 3-finger swipe U / D    : Mission Control / App Exposé (Ctrl + Up / Down)
class YoseiThumbTrackpad extends StatefulWidget {
  final FFI ffi;
  final SessionID sessionId;
  final VoidCallback onPointerClick;

  const YoseiThumbTrackpad({
    super.key,
    required this.ffi,
    required this.sessionId,
    required this.onPointerClick,
  });

  @override
  State<YoseiThumbTrackpad> createState() => _YoseiThumbTrackpadState();
}

class _YoseiThumbTrackpadState extends State<YoseiThumbTrackpad> {
  final Map<int, Offset> _downPos = {};
  final Map<int, Offset> _lastPos = {};
  int _peakPointers = 0;
  DateTime? _gestureStart;
  double _maxTravel = 0.0;
  bool _threeFingerTriggered = false;

  // Hold-to-lock drag state (Nimvo signature UX).
  bool _dragLocked = false;
  Timer? _holdDragTimer;

  // 2-finger smooth scroll state + gentle inertia.
  double _scrollRemX = 0.0;
  double _scrollRemY = 0.0;
  Offset _scrollVel = Offset.zero;
  Timer? _flingTimer;

  // Subtle status HUD inside the pad.
  String? _statusText;
  Timer? _statusTimer;

  @override
  void dispose() {
    _holdDragTimer?.cancel();
    _flingTimer?.cancel();
    _statusTimer?.cancel();
    if (_dragLocked) {
      _dragLocked = false;
      unawaited(widget.ffi.inputModel.tapUp(MouseButtons.left));
    }
    super.dispose();
  }

  void _flashStatus(String text) {
    _statusTimer?.cancel();
    if (mounted) setState(() => _statusText = text);
    _statusTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => _statusText = null);
    });
  }

  void _stopScrollFling() {
    _flingTimer?.cancel();
    _flingTimer = null;
    _scrollVel = Offset.zero;
  }

  void _sendTrackpadScroll(Offset rawDelta) {
    // Dominant-axis soft filter reduces accidental diagonal drift.
    var dx = rawDelta.dx * 1.45;
    var dy = rawDelta.dy * 1.45;
    if (dy.abs() > dx.abs() * 1.65 && dx.abs() < 6.0) {
      dx = 0;
    } else if (dx.abs() > dy.abs() * 1.65 && dy.abs() < 6.0) {
      dy = 0;
    }

    _scrollRemX += dx;
    _scrollRemY += dy;
    final ix = _scrollRemX.truncate();
    final iy = _scrollRemY.truncate();
    _scrollRemX -= ix;
    _scrollRemY -= iy;
    if (ix == 0 && iy == 0) return;

    bind.sessionSendMouse(
      sessionId: widget.sessionId,
      msg: '{"type": "trackpad", "x": "$ix", "y": "$iy"}',
    );
  }

  void _startScrollFling() {
    if (_scrollVel.distance < 2.2) return;
    var vx = _scrollVel.dx.clamp(-24.0, 24.0);
    var vy = _scrollVel.dy.clamp(-24.0, 24.0);
    _flingTimer?.cancel();
    _flingTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      vx *= 0.89;
      vy *= 0.89;
      if (vx.abs() < 0.45 && vy.abs() < 0.45) {
        timer.cancel();
        _flingTimer = null;
        return;
      }
      _sendTrackpadScroll(Offset(vx, vy));
    });
  }

  void _onPointerDown(PointerDownEvent e) {
    _stopScrollFling();
    if (_downPos.isEmpty) {
      _peakPointers = 0;
      _maxTravel = 0.0;
      _threeFingerTriggered = false;
      _gestureStart = DateTime.now();
      _scrollRemX = 0.0;
      _scrollRemY = 0.0;
    }
    _downPos[e.pointer] = e.localPosition;
    _lastPos[e.pointer] = e.localPosition;
    if (_downPos.length > _peakPointers) {
      _peakPointers = _downPos.length;
    }

    if (_downPos.length == 1 && !_dragLocked) {
      _holdDragTimer?.cancel();
      _holdDragTimer = Timer(const Duration(milliseconds: 360), () {
        if (!mounted) return;
        if (_downPos.length == 1 && _maxTravel < 8.0 && !_dragLocked) {
          setState(() => _dragLocked = true);
          HapticFeedback.mediumImpact();
          unawaited(widget.ffi.inputModel.tapDown(MouseButtons.left));
        }
      });
    } else {
      _holdDragTimer?.cancel();
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    final prev = _lastPos[e.pointer];
    final origin = _downPos[e.pointer];
    if (prev == null || origin == null) return;

    final step = e.localPosition - prev;
    _lastPos[e.pointer] = e.localPosition;
    final total = (e.localPosition - origin).distance;
    if (total > _maxTravel) _maxTravel = total;

    if (_maxTravel >= 8.0) {
      _holdDragTimer?.cancel();
    }

    final count = _downPos.length;
    if (count == 1) {
      final speed = step.distance;
      final gain = (1.15 + speed * 0.085).clamp(1.15, 2.85);
      widget.ffi.cursorModel.updatePan(step * gain, Offset.zero, false);
    } else if (count == 2) {
      // Average movement across both fingers for smooth macOS trackpad scroll.
      final avgStep = step * 0.5;
      _scrollVel = _scrollVel * 0.6 + avgStep * 0.4;
      _sendTrackpadScroll(avgStep);
    } else if (count >= 3 && !_threeFingerTriggered) {
      double dx = 0;
      double dy = 0;
      for (final entry in _downPos.entries) {
        final cur = _lastPos[entry.key];
        if (cur != null) {
          dx += cur.dx - entry.value.dx;
          dy += cur.dy - entry.value.dy;
        }
      }
      dx /= count;
      dy /= count;
      const thr = 46.0;
      if (dx.abs() > thr && dx.abs() > dy.abs() * 1.35) {
        _threeFingerTriggered = true;
        HapticFeedback.mediumImpact();
        if (dx < 0) {
          sendMacShortcut(widget.sessionId, 'VK_RIGHT', ctrl: true);
          _flashStatus('Next Space');
        } else {
          sendMacShortcut(widget.sessionId, 'VK_LEFT', ctrl: true);
          _flashStatus('Previous Space');
        }
      } else if (dy.abs() > thr && dy.abs() > dx.abs() * 1.35) {
        _threeFingerTriggered = true;
        HapticFeedback.mediumImpact();
        if (dy < 0) {
          sendMacShortcut(widget.sessionId, 'VK_UP', ctrl: true);
          _flashStatus('Mission Control');
        } else {
          sendMacShortcut(widget.sessionId, 'VK_DOWN', ctrl: true);
          _flashStatus('App Exposé');
        }
      }
    }
  }

  void _onPointerUpOrCancel(int pointer, {bool cancelled = false}) {
    _holdDragTimer?.cancel();
    _downPos.remove(pointer);
    _lastPos.remove(pointer);

    if (_downPos.isEmpty) {
      final elapsedMs = _gestureStart == null
          ? 9999
          : DateTime.now().difference(_gestureStart!).inMilliseconds;
      final isTap = !cancelled && _maxTravel < 10.0 && elapsedMs < 290;

      if (isTap && _peakPointers == 1) {
        if (_dragLocked) {
          setState(() => _dragLocked = false);
          HapticFeedback.lightImpact();
          unawaited(widget.ffi.inputModel.tapUp(MouseButtons.left));
        } else {
          HapticFeedback.selectionClick();
          unawaited(widget.ffi.inputModel.tap(MouseButtons.left));
          widget.onPointerClick();
        }
      } else if (isTap && _peakPointers == 2) {
        if (_dragLocked) {
          setState(() => _dragLocked = false);
          unawaited(widget.ffi.inputModel.tapUp(MouseButtons.left));
        }
        HapticFeedback.lightImpact();
        unawaited(widget.ffi.inputModel.tap(MouseButtons.right));
        _flashStatus('Right Click');
      } else if (!cancelled && _peakPointers == 2 && _maxTravel >= 10.0) {
        _startScrollFling();
      }

      _peakPointers = 0;
      _maxTravel = 0.0;
      _threeFingerTriggered = false;
      _gestureStart = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeBorder = _dragLocked
        ? const Color(0xFF60A5FA).withOpacity(0.85)
        : Colors.white.withOpacity(0.09);

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerUpOrCancel(e.pointer),
      onPointerCancel: (e) =>
          _onPointerUpOrCancel(e.pointer, cancelled: true),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: RadialGradient(
            center: Alignment.center,
            radius: 0.95,
            colors: _dragLocked
                ? [
                    const Color(0xFF60A5FA).withOpacity(0.11),
                    const Color(0xFF0E1118),
                  ]
                : [
                    Colors.white.withOpacity(0.055),
                    const Color(0xFF0E1017),
                  ],
          ),
          border: Border.all(
            color: activeBorder,
            width: _dragLocked ? 1.4 : 0.9,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_dragLocked || _statusText != null)
              Positioned(
                top: 10,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: _dragLocked
                            ? const Color(0xFF60A5FA).withOpacity(0.22)
                            : Colors.white.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _dragLocked
                              ? const Color(0xFF60A5FA).withOpacity(0.65)
                              : Colors.white.withOpacity(0.14),
                          width: 0.75,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_dragLocked) ...[
                            const Icon(
                              Icons.lock_open_rounded,
                              size: 12,
                              color: Color(0xFF93C5FD),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            _dragLocked
                                ? 'Drag locked · Tap to release'
                                : _statusText!,
                            style: TextStyle(
                              color: _dragLocked
                                  ? const Color(0xFFDBEAFE)
                                  : YoseiColors.textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (!_dragLocked && _statusText == null)
              Center(
                child: IgnorePointer(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.touch_app_rounded,
                        size: 20,
                        color: Colors.white.withOpacity(0.14),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '1-tap click  ·  2-tap right  ·  2-drag scroll  ·  hold drag',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.24),
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Full 5-row custom Mac keyboard inspired by Nimvo (IMG_5144.png).
///
/// Features:
///   - Dedicated `1-0` number row with shifted symbol captions (`! @ # $ % ...`)
///   - True Mac bottom row: `esc | ⌃ | ⌥ | ⌘ | space | return`
///   - One-thumb sticky modifiers (tap to arm, double-tap to lock)
///   - Page 2 (`#+=`): coding punctuation (`- = [ ] \ ; ' , . /` + shifted),
///     F1–F12, arrow cluster, Home/End/PgUp/PgDn/Del, and ⌘Z / ⌘C / ⌘V
///   - Key-repeat on Backspace, Delete, Space, and Arrow keys
class YoseiCustomMacKeyboard extends StatefulWidget {
  final SessionID sessionId;
  final InputModel inputModel;
  final _MacKeyPage page;
  final VoidCallback onTogglePage;

  const YoseiCustomMacKeyboard({
    super.key,
    required this.sessionId,
    required this.inputModel,
    required this.page,
    required this.onTogglePage,
  });

  @override
  State<YoseiCustomMacKeyboard> createState() => _YoseiCustomMacKeyboardState();
}

class _YoseiCustomMacKeyboardState extends State<YoseiCustomMacKeyboard> {
  YoseiModState _ctrl = YoseiModState.off;
  YoseiModState _alt = YoseiModState.off;
  YoseiModState _command = YoseiModState.off;
  YoseiModState _shift = YoseiModState.off;
  bool _capsLock = false;

  final Map<String, DateTime> _lastModTap = {};

  bool get _shiftOn => _shift != YoseiModState.off;
  bool get _ctrlOn => _ctrl != YoseiModState.off;
  bool get _altOn => _alt != YoseiModState.off;
  bool get _cmdOn => _command != YoseiModState.off;
  bool get _anyNonShiftMod => _ctrlOn || _altOn || _cmdOn;

  void _toggleModifier(String id, YoseiModState current, ValueChanged<YoseiModState> set) {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    final prev = _lastModTap[id];
    _lastModTap[id] = now;
    final isDouble = prev != null && now.difference(prev).inMilliseconds < 320;

    setState(() {
      if (isDouble && current != YoseiModState.locked) {
        set(YoseiModState.locked);
      } else if (current == YoseiModState.off) {
        set(YoseiModState.armed);
      } else {
        set(YoseiModState.off);
      }
    });
  }

  void _consumeArmedModifiers() {
    bool changed = false;
    if (_ctrl == YoseiModState.armed) {
      _ctrl = YoseiModState.off;
      changed = true;
    }
    if (_alt == YoseiModState.armed) {
      _alt = YoseiModState.off;
      changed = true;
    }
    if (_command == YoseiModState.armed) {
      _command = YoseiModState.off;
      changed = true;
    }
    if (_shift == YoseiModState.armed) {
      _shift = YoseiModState.off;
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  String _vkForChar(String base) {
    final lower = base.toLowerCase();
    if (lower.length == 1) {
      final code = lower.codeUnitAt(0);
      if (code >= 97 && code <= 122) return 'VK_${lower.toUpperCase()}';
      if (code >= 48 && code <= 57) return 'VK_$lower';
    }
    switch (base) {
      case ',':
        return 'VK_COMMA';
      case '/':
        return 'VK_SLASH';
      case ';':
        return 'VK_SEMICOLON';
      case "'":
        return 'VK_QUOTE';
      case '[':
        return 'VK_LBRACKET';
      case ']':
        return 'VK_RBRACKET';
      case '\\':
        return 'VK_BACKSLASH';
      case '-':
        return 'VK_MINUS';
      case '=':
        return 'VK_PLUS';
      default:
        return base;
    }
  }

  void _sendPrintable(String normal, {String? shifted, bool isLetter = false}) {
    final useShift = _shiftOn;
    final useUpper = isLetter ? (useShift ^ _capsLock) : useShift;

    if (_anyNonShiftMod) {
      bind.sessionInputKey(
        sessionId: widget.sessionId,
        name: _vkForChar(normal),
        down: false,
        press: true,
        alt: _altOn,
        ctrl: _ctrlOn,
        shift: useShift,
        command: _cmdOn,
      );
    } else {
      final out = useUpper
          ? (shifted ?? (isLetter ? normal.toUpperCase() : normal))
          : normal;
      bind.sessionInputString(sessionId: widget.sessionId, value: out);
    }
    _consumeArmedModifiers();
  }

  void _sendControlKey(String vkName) {
    bind.sessionInputKey(
      sessionId: widget.sessionId,
      name: vkName,
      down: false,
      press: true,
      alt: _altOn,
      ctrl: _ctrlOn,
      shift: _shiftOn,
      command: _cmdOn,
    );
    _consumeArmedModifiers();
  }

  Widget _buildKeyRow(List<Widget> keys) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: keys,
      ),
    );
  }

  Widget _letterKey(String ch) {
    final upper = _shiftOn ^ _capsLock;
    return _MacKeyCap(
      flex: 10,
      label: upper ? ch.toUpperCase() : ch,
      onPress: () => _sendPrintable(ch, isLetter: true),
    );
  }

  Widget _dualKey(String normal, String shifted) {
    final showShifted = _shiftOn;
    return _MacKeyCap(
      flex: 10,
      label: showShifted ? shifted : normal,
      secondaryLabel: showShifted ? normal : shifted,
      onPress: () => _sendPrintable(normal, shifted: shifted),
    );
  }

  Widget _modKey(
    String label,
    YoseiModState state,
    VoidCallback onTap, {
    int flex = 12,
    IconData? icon,
  }) {
    return _MacKeyCap(
      flex: flex,
      label: label,
      icon: icon,
      isModifier: true,
      modState: state,
      onPress: onTap,
    );
  }

  Widget _buildBottomRow() {
    return _buildKeyRow([
      _MacKeyCap(
        flex: 13,
        label: widget.page == _MacKeyPage.abc ? '123' : 'ABC',
        isModifier: true,
        fontSize: 12.5,
        onPress: widget.onTogglePage,
      ),
      _MacKeyCap(
        flex: 11,
        label: 'esc',
        isModifier: true,
        fontSize: 11.5,
        onPress: () => _sendControlKey('VK_ESCAPE'),
      ),
      _modKey('⌃', _ctrl, () => _toggleModifier('ctrl', _ctrl, (s) => _ctrl = s),
          flex: 10),
      _modKey('⌥', _alt, () => _toggleModifier('alt', _alt, (s) => _alt = s),
          flex: 10),
      _modKey('⌘', _command,
          () => _toggleModifier('cmd', _command, (s) => _command = s),
          flex: 11),
      _MacKeyCap(
        flex: 28,
        label: 'space',
        fontSize: 12.5,
        repeatable: true,
        onPress: () => _sendControlKey('VK_SPACE'),
      ),
      _MacKeyCap(
        flex: 17,
        icon: Icons.keyboard_return_rounded,
        isModifier: true,
        onPress: () => _sendControlKey('VK_RETURN'),
      ),
    ]);
  }

  Widget _buildAbcRows() {
    return Column(
      children: [
        // Row 1: Compact number & Tab strip (keeps iOS QWERTY rows below full-width).
        _buildKeyRow([
          _MacKeyCap(
            flex: 11,
            icon: Icons.keyboard_tab_rounded,
            isModifier: true,
            onPress: () => _sendControlKey('VK_TAB'),
          ),
          _dualKey('1', '!'),
          _dualKey('2', '@'),
          _dualKey('3', '#'),
          _dualKey('4', r'$'),
          _dualKey('5', '%'),
          _dualKey('6', '^'),
          _dualKey('7', '&'),
          _dualKey('8', '*'),
          _dualKey('9', '('),
          _dualKey('0', ')'),
        ]),
        const SizedBox(height: 6),
        // Row 2: True iOS full-width q..p
        _buildKeyRow([
          for (final ch in ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'])
            _letterKey(ch),
        ]),
        const SizedBox(height: 6),
        // Row 3: True iOS centered a..l with classic half-key side insets
        _buildKeyRow([
          const Spacer(flex: 5),
          for (final ch in ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'])
            _letterKey(ch),
          const Spacer(flex: 5),
        ]),
        const SizedBox(height: 6),
        // Row 4: True iOS Shift + z..m + Backspace
        _buildKeyRow([
          _modKey(
            '',
            _shift,
            () => _toggleModifier('shift', _shift, (s) => _shift = s),
            flex: 14,
            icon: Icons.arrow_upward_rounded,
          ),
          const Spacer(flex: 2),
          for (final ch in ['z', 'x', 'c', 'v', 'b', 'n', 'm']) _letterKey(ch),
          const Spacer(flex: 2),
          _MacKeyCap(
            flex: 14,
            icon: Icons.backspace_outlined,
            isModifier: true,
            repeatable: true,
            onPress: () => _sendControlKey('VK_BACK'),
          ),
        ]),
        const SizedBox(height: 6),
        // Row 5: 123 | esc | ⌃ ⌥ ⌘ | space | return
        _buildBottomRow(),
      ],
    );
  }

  Widget _buildSymbolRows() {
    return Column(
      children: [
        // Row 1: Coding punctuation - = [ ] \ ; ' , . /
        _buildKeyRow([
          _dualKey('-', '_'),
          _dualKey('=', '+'),
          _dualKey('[', '{'),
          _dualKey(']', '}'),
          _dualKey('\\', '|'),
          _dualKey(';', ':'),
          _dualKey("'", '"'),
          _dualKey(',', '<'),
          _dualKey('.', '>'),
          _dualKey('/', '?'),
        ]),
        const SizedBox(height: 5),
        // Row 2: F1..F10
        _buildKeyRow([
          for (var i = 1; i <= 10; i++)
            _MacKeyCap(
              flex: 10,
              label: 'F$i',
              fontSize: 11,
              onPress: () => _sendControlKey('VK_F$i'),
            ),
        ]),
        const SizedBox(height: 5),
        // Row 3: Home PgUp ↑ PgDn End Del F11 F12
        _buildKeyRow([
          _MacKeyCap(
            flex: 12,
            label: 'Home',
            fontSize: 10.5,
            isModifier: true,
            onPress: () => _sendControlKey('VK_HOME'),
          ),
          _MacKeyCap(
            flex: 12,
            label: 'PgUp',
            fontSize: 10.5,
            isModifier: true,
            onPress: () => _sendControlKey('VK_PRIOR'),
          ),
          _MacKeyCap(
            flex: 13,
            icon: Icons.keyboard_arrow_up_rounded,
            repeatable: true,
            onPress: () => _sendControlKey('VK_UP'),
          ),
          _MacKeyCap(
            flex: 12,
            label: 'PgDn',
            fontSize: 10.5,
            isModifier: true,
            onPress: () => _sendControlKey('VK_NEXT'),
          ),
          _MacKeyCap(
            flex: 12,
            label: 'End',
            fontSize: 10.5,
            isModifier: true,
            onPress: () => _sendControlKey('VK_END'),
          ),
          _MacKeyCap(
            flex: 13,
            label: 'Del',
            fontSize: 11,
            isModifier: true,
            repeatable: true,
            onPress: () => _sendControlKey('VK_DELETE'),
          ),
          _MacKeyCap(
            flex: 13,
            label: 'ABC',
            fontSize: 11,
            isModifier: true,
            onPress: widget.onTogglePage,
          ),
        ]),
        const SizedBox(height: 5),
        // Row 4: Shift + Arrows (← ↓ →) + quick ⌘Z ⌘C ⌘V + Backspace
        _buildKeyRow([
          _modKey(
            '',
            _shift,
            () => _toggleModifier('shift', _shift, (s) => _shift = s),
            flex: 12,
            icon: Icons.arrow_upward_rounded,
          ),
          _MacKeyCap(
            flex: 12,
            icon: Icons.keyboard_arrow_left_rounded,
            repeatable: true,
            onPress: () => _sendControlKey('VK_LEFT'),
          ),
          _MacKeyCap(
            flex: 12,
            icon: Icons.keyboard_arrow_down_rounded,
            repeatable: true,
            onPress: () => _sendControlKey('VK_DOWN'),
          ),
          _MacKeyCap(
            flex: 12,
            icon: Icons.keyboard_arrow_right_rounded,
            repeatable: true,
            onPress: () => _sendControlKey('VK_RIGHT'),
          ),
          _MacKeyCap(
            flex: 12,
            label: '⌘Z',
            fontSize: 11,
            isModifier: true,
            onPress: () =>
                sendMacShortcut(widget.sessionId, 'VK_Z', command: true),
          ),
          _MacKeyCap(
            flex: 12,
            label: '⌘C',
            fontSize: 11,
            isModifier: true,
            onPress: () =>
                sendMacShortcut(widget.sessionId, 'VK_C', command: true),
          ),
          _MacKeyCap(
            flex: 12,
            label: '⌘V',
            fontSize: 11,
            isModifier: true,
            onPress: () =>
                sendMacShortcut(widget.sessionId, 'VK_V', command: true),
          ),
          _MacKeyCap(
            flex: 14,
            icon: Icons.backspace_outlined,
            isModifier: true,
            repeatable: true,
            onPress: () => _sendControlKey('VK_BACK'),
          ),
        ]),
        const SizedBox(height: 5),
        // Row 5: esc ⌃ ⌥ ⌘ space return
        _buildBottomRow(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return widget.page == _MacKeyPage.abc
        ? _buildAbcRows()
        : _buildSymbolRows();
  }
}

/// Individual responsive rounded Mac keycap with instant press feedback and
/// optional hold-to-repeat (for Backspace, Delete, Space, and Arrow keys).
class _MacKeyCap extends StatefulWidget {
  final int flex;
  final String label;
  final String? secondaryLabel;
  final IconData? icon;
  final bool isModifier;
  final YoseiModState modState;
  final double? fontSize;
  final bool repeatable;
  final VoidCallback onPress;

  const _MacKeyCap({
    required this.flex,
    this.label = '',
    this.secondaryLabel,
    this.icon,
    this.isModifier = false,
    this.modState = YoseiModState.off,
    this.fontSize,
    this.repeatable = false,
    required this.onPress,
  });

  @override
  State<_MacKeyCap> createState() => _MacKeyCapState();
}

class _MacKeyCapState extends State<_MacKeyCap> {
  bool _pressed = false;
  Timer? _repeatDelay;
  Timer? _repeatTicker;

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  void _stopRepeat() {
    _repeatDelay?.cancel();
    _repeatDelay = null;
    _repeatTicker?.cancel();
    _repeatTicker = null;
  }

  void _onDown(PointerDownEvent _) {
    setState(() => _pressed = true);
    HapticFeedback.lightImpact();
    widget.onPress();
    if (widget.repeatable) {
      _stopRepeat();
      _repeatDelay = Timer(const Duration(milliseconds: 360), () {
        _repeatTicker = Timer.periodic(const Duration(milliseconds: 52), (_) {
          if (!mounted) {
            _stopRepeat();
            return;
          }
          widget.onPress();
        });
      });
    }
  }

  void _onUpOrCancel() {
    _stopRepeat();
    if (_pressed && mounted) {
      setState(() => _pressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isModActive = widget.modState != YoseiModState.off;
    final isLocked = widget.modState == YoseiModState.locked;

    Color bg;
    if (_pressed) {
      bg = const Color(0xFF6B6B72);
    } else if (isModActive) {
      bg = isLocked
          ? YoseiColors.bronze
          : YoseiColors.bronze.withOpacity(0.32);
    } else if (widget.isModifier) {
      bg = const Color(0xFF2B2B31);
    } else {
      bg = const Color(0xFF47474D);
    }

    final fg = isLocked
        ? YoseiColors.primaryButtonFg
        : (isModActive ? const Color(0xFFF9D8B2) : Colors.white);

    return Expanded(
      flex: widget.flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.3),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerUp: (_) => _onUpOrCancel(),
          onPointerCancel: (_) => _onUpOrCancel(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 55),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8.5),
              border: Border.all(
                color: isModActive
                    ? YoseiColors.bronze.withOpacity(0.85)
                    : Colors.white.withOpacity(_pressed ? 0.28 : 0.11),
                width: isModActive ? 1.0 : 0.65,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x88000000),
                  offset: Offset(0, 1.3),
                  blurRadius: 0.6,
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.icon != null)
                  Icon(widget.icon, size: 19, color: fg)
                else if (widget.secondaryLabel != null)
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.label,
                        style: TextStyle(
                          color: fg,
                          fontSize: widget.fontSize ?? 15.0,
                          fontWeight: FontWeight.w400,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.secondaryLabel!,
                        style: TextStyle(
                          color: fg.withOpacity(0.48),
                          fontSize: 9.0,
                          fontWeight: FontWeight.w500,
                          height: 1.0,
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      color: fg,
                      fontSize: widget.fontSize ?? 18.5,
                      fontWeight: widget.isModifier
                          ? FontWeight.w500
                          : FontWeight.w400,
                      letterSpacing: -0.2,
                    ),
                  ),
                if (isLocked)
                  Positioned(
                    top: 3.5,
                    right: 4,
                    child: Container(
                      width: 4.5,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: YoseiColors.primaryButtonFg.withOpacity(0.85),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
