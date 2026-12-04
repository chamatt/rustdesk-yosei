import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart';
import '../../common/widgets/toolbar.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import 'yosei_display_helper.dart';
import 'yosei_gestures.dart';
import 'yosei_theme.dart';

/// Floating Yosei-style Dynamic-Island-aware frosted glass control pill.
class YoseiSessionPill extends StatelessWidget {
  final bool expanded;
  final bool touchMode;
  final bool keyboardOpen;
  final bool dockOpen;
  final bool virtualDisplayActive;
  final String displayBadge;
  final VoidCallback onToggleExpanded;
  final VoidCallback onToggleTouchMode;
  final VoidCallback onToggleKeyboard;
  final VoidCallback onToggleDock;
  final VoidCallback onOpenScreens;
  final VoidCallback onOpenActions;
  final VoidCallback onDisconnect;

  const YoseiSessionPill({
    super.key,
    required this.expanded,
    required this.touchMode,
    required this.keyboardOpen,
    required this.dockOpen,
    required this.virtualDisplayActive,
    required this.displayBadge,
    required this.onToggleExpanded,
    required this.onToggleTouchMode,
    required this.onToggleKeyboard,
    required this.onToggleDock,
    required this.onOpenScreens,
    required this.onOpenActions,
    required this.onDisconnect,
  });

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.of(context).padding;
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final topOffset = isLandscape
        ? (expanded ? 10.0 : 4.0)
        : (padding.top > 20
            ? (expanded ? padding.top + 4 : padding.top - 2)
            : 10.0);

    return Positioned(
      top: topOffset,
      left: padding.left + 8,
      right: padding.right + 8,
      child: Center(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: expanded ? _buildExpandedPill() : _buildCollapsedHandle(),
        ),
      ),
    );
  }

  Widget _buildCollapsedHandle() {
    return GestureDetector(
      key: const ValueKey('yosei-pill-collapsed'),
      onTap: () {
        HapticFeedback.selectionClick();
        onToggleExpanded();
      },
      child: YoseiGlass(
        borderRadius: 999,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        color: const Color(0x8A12151D),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: virtualDisplayActive
                    ? YoseiColors.online
                    : YoseiColors.bronze,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 28,
              height: 3.5,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.55),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedPill() {
    return YoseiGlass(
      key: const ValueKey('yosei-pill-expanded'),
      borderRadius: 999,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      color: YoseiColors.glassStrong,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PillIconButton(
              icon: Icons.close_rounded,
              color: YoseiColors.danger,
              tooltip: 'Disconnect',
              onTap: onDisconnect,
            ),
            _DividerDot(),
            _PillChip(
              icon: Icons.fit_screen_rounded,
              label: displayBadge,
              active: virtualDisplayActive,
              accentDot: virtualDisplayActive,
              onTap: onOpenScreens,
            ),
            const SizedBox(width: 4),
            _PillChip(
              icon: touchMode ? Icons.touch_app_rounded : Icons.mouse_rounded,
              label: touchMode ? 'Direct' : 'Trackpad',
              active: touchMode,
              onTap: () {
                HapticFeedback.selectionClick();
                onToggleTouchMode();
              },
            ),
            const SizedBox(width: 4),
            _PillIconButton(
              icon: Icons.dock_rounded,
              active: dockOpen,
              tooltip: 'Mac Dock',
              onTap: () {
                HapticFeedback.selectionClick();
                onToggleDock();
              },
            ),
            _PillIconButton(
              icon: keyboardOpen
                  ? Icons.keyboard_hide_rounded
                  : Icons.keyboard_rounded,
              active: keyboardOpen,
              tooltip: 'Keyboard',
              onTap: () {
                HapticFeedback.selectionClick();
                onToggleKeyboard();
              },
            ),
            _PillIconButton(
              icon: Icons.more_horiz_rounded,
              tooltip: 'Mac Actions & Options',
              onTap: () {
                HapticFeedback.selectionClick();
                onOpenActions();
              },
            ),
            _PillIconButton(
              icon: Icons.keyboard_arrow_up_rounded,
              color: YoseiColors.textSecondary,
              tooltip: 'Hide (4-finger tap)',
              onTap: () {
                HapticFeedback.selectionClick();
                onToggleExpanded();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DividerDot extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: YoseiColors.borderStrong,
    );
  }
}

class _PillIconButton extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  const _PillIconButton({
    required this.icon,
    this.color,
    this.active = false,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? YoseiColors.bronzeSoft : Colors.transparent,
          ),
          child: Icon(
            icon,
            size: 18,
            color: active
                ? YoseiColors.bronze
                : (color ?? YoseiColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _PillChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool accentDot;
  final VoidCallback onTap;

  const _PillChip({
    required this.icon,
    required this.label,
    this.active = false,
    this.accentDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      canRequestFocus: false,
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: active ? YoseiColors.bronzeSoft : Colors.white.withOpacity(0.06),
          border: Border.all(
            color: active
                ? YoseiColors.bronze.withOpacity(0.45)
                : YoseiColors.border,
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (accentDot) ...[
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: YoseiColors.online,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Icon(
              icon,
              size: 14,
              color: active ? YoseiColors.bronze : YoseiColors.textPrimary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? YoseiColors.bronze : YoseiColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sleek Yosei-style Mac keyboard accessory bar docked above the iOS soft keyboard.
class YoseiMacKeyboardBar extends StatefulWidget {
  final InputModel inputModel;
  final SessionID sessionId;
  final VoidCallback onDismissKeyboard;
  final VoidCallback? onSwitchToCustomKeys;

  const YoseiMacKeyboardBar({
    super.key,
    required this.inputModel,
    required this.sessionId,
    required this.onDismissKeyboard,
    this.onSwitchToCustomKeys,
  });

  @override
  State<YoseiMacKeyboardBar> createState() => _YoseiMacKeyboardBarState();
}

class _YoseiMacKeyboardBarState extends State<YoseiMacKeyboardBar> {
  bool _showFnRow = false;

  Widget _keyCap(
    String label,
    VoidCallback onTap, {
    bool active = false,
    IconData? icon,
    double minWidth = 38,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2.5),
      child: Material(
        color: active ? YoseiColors.bronze : const Color(0xFF232734),
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(9),
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Container(
            constraints: BoxConstraints(minWidth: minWidth, minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: active
                    ? YoseiColors.bronze
                    : Colors.white.withOpacity(0.10),
                width: 0.7,
              ),
            ),
            child: icon != null
                ? Icon(
                    icon,
                    size: 16,
                    color: active
                        ? YoseiColors.primaryButtonFg
                        : YoseiColors.textPrimary,
                  )
                : Text(
                    label,
                    style: TextStyle(
                      color: active
                          ? YoseiColors.primaryButtonFg
                          : YoseiColors.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final im = widget.inputModel;
    final sid = widget.sessionId;

    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: YoseiGlass(
        borderRadius: 0,
        color: const Color(0xEB101219),
      border: const Border(
        top: BorderSide(color: YoseiColors.borderStrong, width: 0.75),
      ),
      padding: const EdgeInsets.fromLTRB(6, 7, 6, 7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (widget.onSwitchToCustomKeys != null)
                  _keyCap('Mac Keys', widget.onSwitchToCustomKeys!,
                      active: true),
                _keyCap('Esc', () => im.inputKey('VK_ESCAPE')),
                _keyCap('Tab', () => im.inputKey('VK_TAB')),
                _keyCap('⌃', () => setState(() => im.ctrl = !im.ctrl),
                    active: im.ctrl),
                _keyCap('⌥', () => setState(() => im.alt = !im.alt),
                    active: im.alt),
                _keyCap('⌘', () => setState(() => im.command = !im.command),
                    active: im.command),
                _keyCap('⇧', () => setState(() => im.shift = !im.shift),
                    active: im.shift),
                _keyCap('fn', () => setState(() => _showFnRow = !_showFnRow),
                    active: _showFnRow),
                _keyCap('⌘Space',
                    () => sendMacShortcut(sid, 'VK_SPACE', command: true)),
                _keyCap('⌘Tab',
                    () => sendMacShortcut(sid, 'VK_TAB', command: true)),
                _keyCap('', widget.onDismissKeyboard,
                    icon: Icons.keyboard_hide_rounded),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _showFnRow
                  ? [
                      for (var i = 1; i <= 12; i++)
                        _keyCap('F$i', () => im.inputKey('VK_F$i')),
                    ]
                  : [
                      _keyCap('⌘C',
                          () => sendMacShortcut(sid, 'VK_C', command: true)),
                      _keyCap('⌘V',
                          () => sendMacShortcut(sid, 'VK_V', command: true)),
                      _keyCap('⌘Z',
                          () => sendMacShortcut(sid, 'VK_Z', command: true)),
                      _keyCap('⌘W',
                          () => sendMacShortcut(sid, 'VK_W', command: true)),
                      _keyCap('⌘T',
                          () => sendMacShortcut(sid, 'VK_T', command: true)),
                      _keyCap('', () => im.inputKey('VK_LEFT'),
                          icon: Icons.keyboard_arrow_left_rounded),
                      _keyCap('', () => im.inputKey('VK_UP'),
                          icon: Icons.keyboard_arrow_up_rounded),
                      _keyCap('', () => im.inputKey('VK_DOWN'),
                          icon: Icons.keyboard_arrow_down_rounded),
                      _keyCap('', () => im.inputKey('VK_RIGHT'),
                          icon: Icons.keyboard_arrow_right_rounded),
                      _keyCap('Del', () => im.inputKey('VK_DELETE')),
                      _keyCap('⏎', () => im.inputKey('VK_RETURN')),
                    ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Yosei-style Screens & Display sheet (Beside vs Only This Screen, HiDPI density,
/// Auto-Fit toggle, and manual display selector).
Future<void> showYoseiScreensSheet({
  required BuildContext context,
  required FFI ffi,
  required bool autoFitEnabled,
  required bool edgeToEdgeEnabled,
  required bool hideDockEnabled,
  required bool autoFillWindowsEnabled,
  required bool autoKeyboardEnabled,
  required YoseiDisplayMode displayMode,
  required YoseiDensity density,
  required YoseiDisplayClient? helperClient,
  required Future<void> Function({
    bool? autoFit,
    bool? edgeToEdge,
    bool? hideDock,
    bool? autoFillWindows,
    bool? autoKeyboard,
    YoseiDisplayMode? mode,
    YoseiDensity? density,
  }) onUpdateDisplayConfig,
}) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: YoseiColors.bgElevated,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      bool autoFit = autoFitEnabled;
      bool edgeToEdge = edgeToEdgeEnabled;
      bool hideDock = hideDockEnabled;
      bool autoFill = autoFillWindowsEnabled;
      bool autoKeyboard = autoKeyboardEnabled;
      YoseiDisplayMode mode = displayMode;
      YoseiDensity curDensity = density;
      bool busy = false;

      return StatefulBuilder(
        builder: (context, setModalState) {
          final displays = ffi.ffiModel.pi.displays;
          final currentDisp = ffi.ffiModel.pi.currentDisplay;
          final helperConnected = helperClient?.helperReachable ?? false;
          final axGranted = helperClient?.accessibilityGranted ?? false;

          Future<void> applyChange({
            bool? newAutoFit,
            bool? newEdge,
            bool? newHideDock,
            bool? newAutoFill,
            bool? newAutoKeyboard,
            YoseiDisplayMode? newMode,
            YoseiDensity? newDensity,
          }) async {
            setModalState(() {
              if (newAutoFit != null) autoFit = newAutoFit;
              if (newEdge != null) edgeToEdge = newEdge;
              if (newHideDock != null) hideDock = newHideDock;
              if (newAutoFill != null) autoFill = newAutoFill;
              if (newAutoKeyboard != null) autoKeyboard = newAutoKeyboard;
              if (newMode != null) mode = newMode;
              if (newDensity != null) curDensity = newDensity;
              busy = true;
            });
            await onUpdateDisplayConfig(
              autoFit: newAutoFit,
              edgeToEdge: newEdge,
              hideDock: newHideDock,
              autoFillWindows: newAutoFill,
              autoKeyboard: newAutoKeyboard,
              mode: newMode,
              density: newDensity,
            );
            if (context.mounted) {
              setModalState(() => busy = false);
            }
          }

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text(
                        'Screens & Fit',
                        style: TextStyle(
                          color: YoseiColors.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const Spacer(),
                      if (busy)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: YoseiColors.bronze,
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: helperConnected
                                ? YoseiColors.online.withOpacity(0.14)
                                : Colors.white.withOpacity(0.06),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            helperConnected
                                ? 'Mac Helper Active'
                                : 'Standard Mirror',
                            style: TextStyle(
                              color: helperConnected
                                  ? YoseiColors.online
                                  : YoseiColors.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Mode cards: Beside Your Mac vs Only This Screen
                  Row(
                    children: [
                      Expanded(
                        child: _ModeCard(
                          icon: Icons.devices_rounded,
                          title: 'Beside Your Mac',
                          subtitle: 'iPhone-shaped second screen',
                          selected: mode == YoseiDisplayMode.beside,
                          onTap: () =>
                              applyChange(newMode: YoseiDisplayMode.beside),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ModeCard(
                          icon: Icons.smartphone_rounded,
                          title: 'Only This Screen',
                          subtitle: 'Primary menu bar on iPhone',
                          selected: mode == YoseiDisplayMode.only,
                          onTap: () =>
                              applyChange(newMode: YoseiDisplayMode.only),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // HiDPI Scale density
                  const Text(
                    'Display Scale (HiDPI)',
                    style: TextStyle(
                      color: YoseiColors.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: YoseiDensity.values.map((d) {
                      final selected = curDensity == d;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: d == YoseiDensity.compact ? 0 : 8,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => applyChange(newDensity: d),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selected
                                    ? YoseiColors.bronzeSoft
                                    : YoseiColors.card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected
                                      ? YoseiColors.bronze
                                      : YoseiColors.border,
                                ),
                              ),
                              child: Text(
                                d.label,
                                style: TextStyle(
                                  color: selected
                                      ? YoseiColors.bronze
                                      : YoseiColors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),

                  // Auto-fit & Edge-to-edge toggles
                  _SettingRow(
                    title: 'Auto-Shape Mac Display',
                    subtitle: 'Match iPhone aspect ratio & rotation via helper',
                    value: autoFit,
                    onChanged: (v) => applyChange(newAutoFit: v),
                  ),
                  _SettingRow(
                    title: 'Edge-to-Edge Full Bleed',
                    subtitle: 'Fill iPhone display past safe-area bars',
                    value: edgeToEdge,
                    onChanged: (v) => applyChange(newEdge: v),
                  ),
                  _SettingRow(
                    title: 'Auto-Hide Mac Dock',
                    subtitle: 'Hide cramped Mac Dock & use Yosei Virtual Dock',
                    value: hideDock,
                    onChanged: (v) => applyChange(newHideDock: v),
                  ),
                  _SettingRow(
                    title: 'Auto-Fill App Windows',
                    subtitle: 'Snap active Mac apps full-screen to iPhone',
                    value: autoFill,
                    onChanged: (v) => applyChange(newAutoFill: v),
                  ),
                  _SettingRow(
                    title: 'Auto Keyboard on Text Input',
                    subtitle: 'Show iOS keyboard automatically when clicking text fields',
                    value: autoKeyboard,
                    onChanged: (v) => applyChange(newAutoKeyboard: v),
                  ),
                  if (helperConnected && autoFill && !axGranted)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: YoseiColors.bronzeSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: YoseiColors.bronze.withOpacity(0.4)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.accessibility_new_rounded,
                              color: YoseiColors.bronze, size: 18),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Allow Accessibility for yoseidesk-helper on your Mac to auto-snap windows full screen.',
                              style: TextStyle(
                                color: YoseiColors.textPrimary,
                                fontSize: 12,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () async {
                              await helperClient?.openAccessibilitySettings();
                            },
                            child: const Text('Grant'),
                          ),
                        ],
                      ),
                    ),

                  if (displays.length > 1) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Switch Mac Display',
                      style: TextStyle(
                        color: YoseiColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: List.generate(displays.length, (i) {
                        final d = displays[i];
                        final active = currentDisp == i;
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            await bind.sessionSwitchDisplay(
                              isDesktop: false,
                              sessionId: ffi.sessionId,
                              value: Int32List.fromList([i]),
                            );
                            ffi.ffiModel.pi.currentDisplay = i;
                            await ffi.canvasModel.updateViewStyle();
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? YoseiColors.bronzeSoft
                                  : YoseiColors.card,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: active
                                    ? YoseiColors.bronze
                                    : YoseiColors.border,
                              ),
                            ),
                            child: Text(
                              'Display ${i + 1} · ${d.width}×${d.height}',
                              style: TextStyle(
                                color: active
                                    ? YoseiColors.bronze
                                    : YoseiColors.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Yosei-style Mac Actions & Gestures sheet (plus access to full RustDesk menu).
Future<void> showYoseiActionsSheet({
  required BuildContext context,
  required SessionID sessionId,
  required VoidCallback onOpenRustDeskDisplayOptions,
  required VoidCallback onOpenRustDeskFullActions,
  required VoidCallback onOpenChat,
  required VoidCallback onDisconnect,
}) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: YoseiColors.bgElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      Widget quickTile(IconData icon, String label, VoidCallback onTap) {
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            HapticFeedback.lightImpact();
            Navigator.of(ctx).pop();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
              color: YoseiColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: YoseiColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: YoseiColors.bronze, size: 22),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: YoseiColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Mac Controls',
                style: TextStyle(
                  color: YoseiColors.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 14),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.28,
                children: [
                  quickTile(
                    Icons.grid_view_rounded,
                    'Mission Control',
                    () => sendMacShortcut(sessionId, 'VK_UP', ctrl: true),
                  ),
                  quickTile(
                    Icons.layers_rounded,
                    'App Exposé',
                    () => sendMacShortcut(sessionId, 'VK_DOWN', ctrl: true),
                  ),
                  quickTile(
                    Icons.search_rounded,
                    'Spotlight',
                    () => sendMacShortcut(sessionId, 'VK_SPACE', command: true),
                  ),
                  quickTile(
                    Icons.arrow_back_rounded,
                    'Prev Space',
                    () => sendMacShortcut(sessionId, 'VK_LEFT', ctrl: true),
                  ),
                  quickTile(
                    Icons.arrow_forward_rounded,
                    'Next Space',
                    () => sendMacShortcut(sessionId, 'VK_RIGHT', ctrl: true),
                  ),
                  quickTile(
                    Icons.swap_horiz_rounded,
                    'Switch App',
                    () => sendMacShortcut(sessionId, 'VK_TAB', command: true),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: YoseiColors.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: YoseiColors.border),
                ),
                child: const Text(
                  'Gestures: Pinch = Zoom · 3-finger up/down = Scroll · 3-finger L/R = Spaces · 4-finger up/down = Mission Control / Exposé · 4-finger tap = Controls',
                  style: TextStyle(
                    color: YoseiColors.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: YoseiColors.textPrimary,
                        side: const BorderSide(color: YoseiColors.borderStrong),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        onOpenRustDeskDisplayOptions();
                      },
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: const Text('Quality & View'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: YoseiColors.textPrimary,
                        side: const BorderSide(color: YoseiColors.borderStrong),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        onOpenRustDeskFullActions();
                      },
                      icon: const Icon(Icons.apps_rounded, size: 17),
                      label: const Text('All Tools'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? YoseiColors.bronzeSoft : YoseiColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? YoseiColors.bronze : YoseiColors.border,
            width: selected ? 1.2 : 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 22,
              color: selected ? YoseiColors.bronze : YoseiColors.textSecondary,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                color: selected ? YoseiColors.bronze : YoseiColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                color: YoseiColors.textSecondary,
                fontSize: 11.5,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: YoseiColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: YoseiColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeColor: YoseiColors.bronze,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}


/// Native iOS frosted-glass Virtual Mac Dock powered live by `yoseidesk-helper`.
class YoseiVirtualDock extends StatelessWidget {
  final List<MacAppItem> apps;
  final bool loading;
  final bool accessibilityGranted;
  final ValueChanged<MacAppItem> onSelectApp;
  final VoidCallback onSpotlight;
  final VoidCallback onFillWindow;
  final VoidCallback onRefresh;
  final VoidCallback onClose;

  const YoseiVirtualDock({
    super.key,
    required this.apps,
    required this.loading,
    required this.accessibilityGranted,
    required this.onSelectApp,
    required this.onSpotlight,
    required this.onFillWindow,
    required this.onRefresh,
    required this.onClose,
  });

  Widget _actionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: SizedBox(
          width: 54,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent ? YoseiColors.bronzeSoft : YoseiColors.card,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: accent
                        ? YoseiColors.bronze.withOpacity(0.55)
                        : YoseiColors.borderStrong,
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 21,
                  color: accent ? YoseiColors.bronze : YoseiColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: YoseiColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _appTile(MacAppItem app) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          onSelectApp(app);
        },
        child: SizedBox(
          width: 58,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: app.active
                        ? YoseiColors.bronze
                        : Colors.transparent,
                    width: 1.5,
                  ),
                  color: app.active
                      ? YoseiColors.bronzeSoft
                      : Colors.white.withOpacity(0.04),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: app.iconBytes != null
                      ? Image.memory(
                          app.iconBytes!,
                          width: 42,
                          height: 42,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        )
                      : Center(
                          child: Text(
                            app.name.isNotEmpty
                                ? app.name[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              color: YoseiColors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                app.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: app.active
                      ? YoseiColors.textPrimary
                      : YoseiColors.textSecondary,
                  fontSize: 10,
                  fontWeight: app.active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: app.active
                      ? YoseiColors.bronze
                      : (app.running
                          ? Colors.white.withOpacity(0.6)
                          : Colors.transparent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mqPad = MediaQuery.of(context).padding;
    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          mqPad.left > 12 ? mqPad.left : 12,
          0,
          mqPad.right > 12 ? mqPad.right : 12,
          mqPad.bottom > 8 ? mqPad.bottom : 12,
        ),
        child: YoseiGlass(
          borderRadius: 24,
          color: const Color(0xE611141C),
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const SizedBox(width: 8),
                  const Icon(Icons.apps_rounded,
                      size: 14, color: YoseiColors.bronze),
                  const SizedBox(width: 6),
                  const Text(
                    'Mac Dock',
                    style: TextStyle(
                      color: YoseiColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(999),
                    onTap: onRefresh,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.refresh_rounded,
                          size: 15, color: YoseiColors.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(999),
                    onTap: onClose,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.keyboard_arrow_down_rounded,
                          size: 18, color: YoseiColors.textSecondary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 70,
                child: loading && apps.isEmpty
                    ? const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: YoseiColors.bronze,
                          ),
                        ),
                      )
                    : ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _actionTile(
                            icon: Icons.search_rounded,
                            label: 'Spotlight',
                            accent: true,
                            onTap: onSpotlight,
                          ),
                          _actionTile(
                            icon: Icons.open_in_full_rounded,
                            label: 'Fill',
                            onTap: onFillWindow,
                          ),
                          Container(
                            width: 1,
                            margin: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 10),
                            color: YoseiColors.borderStrong,
                          ),
                          for (final app in apps) _appTile(app),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Yosei-styled bottom sheet replacing the stock Material popup menu for all
/// RustDesk session tools (`showActions`) on iOS.
Future<void> showYoseiAllToolsSheet({
  required BuildContext context,
  required List<TTextMenu> items,
}) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: YoseiColors.bgElevated,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      final maxHeight = MediaQuery.of(ctx).size.height * 0.72;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Text(
                  'Session Tools',
                  style: TextStyle(
                    color: YoseiColors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, index) {
                    final item = items[index];
                    return Material(
                      color: YoseiColors.card,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(ctx).pop();
                          item.onPressed?.call();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: YoseiColors.border),
                          ),
                          child: IconTheme(
                            data: const IconThemeData(
                              color: YoseiColors.bronze,
                              size: 20,
                            ),
                            child: DefaultTextStyle(
                              style: const TextStyle(
                                color: YoseiColors.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                              ),
                              child: Row(
                                children: [
                                  Expanded(child: item.child),
                                  if (item.trailingIcon != null) ...[
                                    const SizedBox(width: 12),
                                    item.trailingIcon!,
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}


/// Compact session chrome that lives strictly inside the iPhone Dynamic Island
/// / Notch safe-area "ears" (left & right of the island in portrait, top &
/// bottom of the island in landscape), stealing zero pixels from the Mac screen.
class YoseiNotchControlsBar extends StatelessWidget {
  final YoseiSafeLayout layout;
  final bool touchMode;
  final bool keyboardOpen;
  final bool virtualDisplayActive;
  final bool isZoomedIn;
  final VoidCallback onToggleTouchMode;
  final VoidCallback onToggleKeyboard;
  final VoidCallback onOpenScreens;
  final VoidCallback onOpenActions;
  final VoidCallback onResetZoom;
  final VoidCallback onDisconnect;

  const YoseiNotchControlsBar({
    super.key,
    required this.layout,
    required this.touchMode,
    required this.keyboardOpen,
    required this.virtualDisplayActive,
    required this.isZoomedIn,
    required this.onToggleTouchMode,
    required this.onToggleKeyboard,
    required this.onOpenScreens,
    required this.onOpenActions,
    required this.onResetZoom,
    required this.onDisconnect,
  });

  Widget _earButton({
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
    bool accentDot = false,
    Color? iconColor,
    String? tooltip,
    double size = 30,
  }) {
    final btn = InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: active
              ? YoseiColors.bronzeSoft
              : Colors.white.withOpacity(0.08),
          shape: BoxShape.circle,
          border: Border.all(
            color: active
                ? YoseiColors.bronze.withOpacity(0.55)
                : Colors.white.withOpacity(0.10),
            width: 0.8,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              icon,
              size: size * 0.54,
              color: iconColor ??
                  (active ? YoseiColors.bronze : YoseiColors.textPrimary),
            ),
            if (accentDot)
              Positioned(
                top: 5,
                right: 5,
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    color: YoseiColors.online,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip, child: btn);
    }
    return btn;
  }

  Widget _zoomResetChip() {
    return InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        HapticFeedback.selectionClick();
        onResetZoom();
      },
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 6.5),
        decoration: BoxDecoration(
          color: YoseiColors.bronzeSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: YoseiColors.bronze.withOpacity(0.55),
            width: 0.8,
          ),
        ),
        alignment: Alignment.center,
        child: const Text(
          '1×',
          style: TextStyle(
            color: YoseiColors.bronze,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (layout.isPortrait) {
      final topInset = layout.topInset;
      const btnSize = 26.0;
      final topPad = ((topInset - btnSize) * 0.54).clamp(6.0, 22.0);
      return Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: topInset,
        child: Focus(
          canRequestFocus: false,
          descendantsAreFocusable: false,
          child: Container(
            color: YoseiColors.bg,
            padding: EdgeInsets.only(
              top: topPad,
              left: 8,
              right: 8,
            ),
            alignment: Alignment.topCenter,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _earButton(
                  icon: Icons.close_rounded,
                  iconColor: const Color(0xFFF87171),
                  tooltip: 'Disconnect',
                  onTap: onDisconnect,
                  size: btnSize,
                ),
                const SizedBox(width: 5),
                _earButton(
                  icon: touchMode
                      ? Icons.touch_app_rounded
                      : Icons.mouse_rounded,
                  active: touchMode,
                  tooltip: touchMode ? 'Direct Touch' : 'Trackpad',
                  onTap: onToggleTouchMode,
                  size: btnSize,
                ),
                const SizedBox(width: 5),
                _earButton(
                  icon: Icons.fit_screen_rounded,
                  active: virtualDisplayActive,
                  accentDot: virtualDisplayActive,
                  tooltip: 'Screens & Scale',
                  onTap: onOpenScreens,
                  size: btnSize,
                ),
                const Spacer(),
                if (isZoomedIn) ...[
                  _zoomResetChip(),
                  const SizedBox(width: 5),
                ],
                _earButton(
                  icon: keyboardOpen
                      ? Icons.keyboard_hide_rounded
                      : Icons.keyboard_rounded,
                  active: keyboardOpen,
                  tooltip: 'Keyboard',
                  onTap: onToggleKeyboard,
                  size: btnSize,
                ),
                const SizedBox(width: 5),
                _earButton(
                  icon: Icons.more_horiz_rounded,
                  tooltip: 'Mac Actions & Shortcuts',
                  onTap: onOpenActions,
                  size: btnSize,
                ),
              ],
            ),
          ),
        ),
      );
    }

    const btnSize = 30.0;
    return Positioned(
      top: 0,
      bottom: 0,
      left: 0,
      width: layout.leftInset,
      child: Focus(
        canRequestFocus: false,
        descendantsAreFocusable: false,
        child: Container(
          color: YoseiColors.bg,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _earButton(
                icon: Icons.close_rounded,
                iconColor: const Color(0xFFF87171),
                tooltip: 'Disconnect',
                onTap: onDisconnect,
                size: btnSize,
              ),
              const SizedBox(height: 8),
              _earButton(
                icon:
                    touchMode ? Icons.touch_app_rounded : Icons.mouse_rounded,
                active: touchMode,
                tooltip: touchMode ? 'Direct Touch' : 'Trackpad',
                onTap: onToggleTouchMode,
                size: btnSize,
              ),
              const SizedBox(height: 8),
              _earButton(
                icon: Icons.fit_screen_rounded,
                active: virtualDisplayActive,
                accentDot: virtualDisplayActive,
                tooltip: 'Screens & Scale',
                onTap: onOpenScreens,
                size: btnSize,
              ),
              const Spacer(),
              if (isZoomedIn) ...[
                _zoomResetChip(),
                const SizedBox(height: 8),
              ],
              _earButton(
                icon: keyboardOpen
                    ? Icons.keyboard_hide_rounded
                    : Icons.keyboard_rounded,
                active: keyboardOpen,
                tooltip: 'Keyboard',
                onTap: onToggleKeyboard,
                size: btnSize,
              ),
              const SizedBox(height: 8),
              _earButton(
                icon: Icons.more_horiz_rounded,
                tooltip: 'Mac Actions & Shortcuts',
                onTap: onOpenActions,
                size: btnSize,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Persistent single-row Mac Dock nestled cleanly inside the iPhone bottom safe
/// area when fully zoomed out (zero pixels overlapping the Mac screen). Smoothly
/// slides away when zoomed in or when the soft keyboard opens.
class YoseiPersistentDock extends StatelessWidget {
  final YoseiSafeLayout layout;
  final bool visible;
  final List<MacAppItem> apps;
  final bool loading;
  final void Function(MacAppItem app) onSelectApp;
  final VoidCallback onSpotlight;
  final VoidCallback onFillWindow;
  final VoidCallback onRefresh;

  const YoseiPersistentDock({
    super.key,
    required this.layout,
    required this.visible,
    required this.apps,
    required this.loading,
    required this.onSelectApp,
    required this.onSpotlight,
    required this.onFillWindow,
    required this.onRefresh,
  });

  Widget _actionIcon({
    required IconData icon,
    required VoidCallback onTap,
    required double size,
    bool accent = false,
    String? tooltip,
  }) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: accent
                    ? YoseiColors.bronzeSoft
                    : Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(size * 0.28),
                border: Border.all(
                  color: accent
                      ? YoseiColors.bronze.withOpacity(0.5)
                      : YoseiColors.border,
                  width: 0.8,
                ),
              ),
              child: Icon(
                icon,
                size: size * 0.56,
                color: accent ? YoseiColors.bronze : YoseiColors.textPrimary,
              ),
            ),
            const SizedBox(height: 5),
          ],
        ),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip, child: child) : child;
  }

  Widget _appIcon(MacAppItem app, double size) {
    final iconBytes = app.iconBytes;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.selectionClick();
          onSelectApp(app);
        },
        child: Tooltip(
          message: app.name,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: app.active
                      ? YoseiColors.bronzeSoft
                      : Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(size * 0.28),
                  border: Border.all(
                    color: app.active
                        ? YoseiColors.bronze.withOpacity(0.8)
                        : Colors.white.withOpacity(0.08),
                    width: app.active ? 1.2 : 0.7,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: iconBytes != null
                    ? Padding(
                        padding: const EdgeInsets.all(2.5),
                        child: Image.memory(
                          iconBytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        ),
                      )
                    : Icon(
                        Icons.apps_rounded,
                        size: size * 0.55,
                        color: YoseiColors.textSecondary,
                      ),
              ),
              const SizedBox(height: 2),
              Container(
                width: app.active ? 6 : 3,
                height: 3,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: app.active
                      ? YoseiColors.bronze
                      : (app.running
                          ? Colors.white.withOpacity(0.55)
                          : Colors.transparent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = layout.dockBandHeight;
    if (height <= 0) return const SizedBox.shrink();
    final iconSize = layout.isPortrait ? 28.0 : 24.0;
    final bottomPad = layout.dockBottomPadding;

    return Positioned(
      left: layout.leftInset,
      right: layout.rightInset,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, 1.0),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 150),
            child: Focus(
              canRequestFocus: false,
              descendantsAreFocusable: false,
              child: Container(
                decoration: const BoxDecoration(
                  color: YoseiColors.bg,
                  border: Border(
                    top: BorderSide(color: YoseiColors.border, width: 0.6),
                  ),
                ),
                padding: EdgeInsets.only(
                  left: 10,
                  right: 10,
                  top: layout.isPortrait ? 5.0 : 4.0,
                  bottom: bottomPad,
                ),
                alignment: Alignment.center,
                child: loading && apps.isEmpty
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: YoseiColors.bronze,
                        ),
                      )
                    : ListView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        children: [
                          _actionIcon(
                            icon: Icons.search_rounded,
                            size: iconSize,
                            accent: true,
                            tooltip: 'Spotlight',
                            onTap: onSpotlight,
                          ),
                          _actionIcon(
                            icon: Icons.open_in_full_rounded,
                            size: iconSize,
                            tooltip: 'Fill Window',
                            onTap: onFillWindow,
                          ),
                          Container(
                            width: 1,
                            margin: const EdgeInsets.fromLTRB(5, 4, 5, 9),
                            color: YoseiColors.borderStrong,
                          ),
                          for (final app in apps) _appIcon(app, iconSize),
                          _actionIcon(
                            icon: Icons.refresh_rounded,
                            size: iconSize,
                            tooltip: 'Refresh Apps',
                            onTap: onRefresh,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
