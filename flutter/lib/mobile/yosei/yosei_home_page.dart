import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/mobile/pages/scan_page.dart';
import 'package:flutter_hbb/mobile/pages/settings_page.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../common/widgets/autocomplete.dart';
import 'yosei_display_helper.dart';
import 'yosei_theme.dart';

class YoseiHomePage extends StatefulWidget {
  const YoseiHomePage({super.key});

  @override
  State<YoseiHomePage> createState() => _YoseiHomePageState();
}

class _YoseiHomePageState extends State<YoseiHomePage>
    with WidgetsBindingObserver {
  final _idController = IDTextEditingController();
  final _quickAddressController = TextEditingController();
  final _allPeersLoader = AllPeersLoader();
  StreamSubscription? _uniLinksSubscription;

  List<SavedMac> _savedMacs = [];
  final Map<String, HelperHealth> _healthByAddress = {};
  bool _checkingHealth = false;

  bool _autoFit = true;
  bool _edgeToEdge = true;
  YoseiDisplayMode _displayMode = YoseiDisplayMode.beside;
  YoseiDensity _density = YoseiDensity.balanced;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!isWeb) {
      _uniLinksSubscription = listenUniLinks();
    }
    if (!Get.isRegistered<IDTextEditingController>()) {
      Get.put<IDTextEditingController>(_idController);
    }
    _allPeersLoader.init(setState);
    _allPeersLoader.getAllPeers();
    _loadPrefs();
    _refreshHealth();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _uniLinksSubscription?.cancel();
    _quickAddressController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshHealth();
    }
  }

  void _loadPrefs() {
    setState(() {
      _savedMacs = YoseiPrefs.getSavedMacs();
      _autoFit = YoseiPrefs.autoFit;
      _edgeToEdge = YoseiPrefs.edgeToEdge;
      _displayMode = YoseiPrefs.displayMode;
      _density = YoseiPrefs.density;
    });
  }

  Future<void> _refreshHealth() async {
    if (_checkingHealth) return;
    setState(() => _checkingHealth = true);
    final macs = YoseiPrefs.getSavedMacs();
    await Future.wait(macs.map((m) async {
      final health = await YoseiDisplayClient.checkHealth(
        m.helperHost,
        port: m.helperPort,
      );
      _healthByAddress[m.address] = health;
    }));
    if (mounted) {
      setState(() => _checkingHealth = false);
    }
  }

  void _connectTo(String address) {
    final cleaned = address.trim();
    if (cleaned.isEmpty) return;
    HapticFeedback.mediumImpact();
    _idController.id = cleaned;
    connect(context, cleaned);
  }

  Future<void> _showAddOrEditMacSheet({SavedMac? existing, int? index}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    final helperCtrl = TextEditingController(text: existing?.helperHost ?? '');
    bool autoFit = existing?.autoFit ?? true;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: YoseiColors.bgElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                MediaQuery.of(context).viewInsets.bottom + 24,
              ),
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
                  Text(
                    existing == null ? 'Add Mac' : 'Edit Mac',
                    style: const TextStyle(
                      color: YoseiColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Enter your Mac’s Tailscale IP, local IP, or RustDesk ID.',
                    style: TextStyle(
                      color: YoseiColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(color: YoseiColors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Mac Name',
                      hintText: 'MacBook Air',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: addrCtrl,
                    style: const TextStyle(color: YoseiColors.textPrimary),
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'RustDesk Address or ID',
                      hintText: '100.64.0.1',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: helperCtrl,
                    style: const TextStyle(color: YoseiColors.textPrimary),
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Display Helper Host (optional)',
                      hintText: 'Same as address if empty',
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeColor: YoseiColors.bronze,
                    title: const Text(
                      'Auto-fit Mac display to iPhone',
                      style: TextStyle(
                        color: YoseiColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: autoFit,
                    onChanged: (v) => setModalState(() => autoFit = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (existing != null && index != null) ...[
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: YoseiColors.danger,
                              side: BorderSide(
                                color: YoseiColors.danger.withOpacity(0.45),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () async {
                              final updated = List<SavedMac>.from(_savedMacs)
                                ..removeAt(index);
                              await YoseiPrefs.saveMacs(updated);
                              _loadPrefs();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                            child: const Text('Remove'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: YoseiColors.primaryButtonBg,
                            foregroundColor: YoseiColors.primaryButtonFg,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () async {
                            final addr = addrCtrl.text.trim();
                            if (addr.isEmpty) return;
                            final helper = helperCtrl.text.trim().isEmpty
                                ? addr.split(':').first
                                : helperCtrl.text.trim();
                            final mac = SavedMac(
                              name: nameCtrl.text.trim().isEmpty
                                  ? addr
                                  : nameCtrl.text.trim(),
                              address: addr,
                              helperHost: helper,
                              autoFit: autoFit,
                            );
                            final updated = List<SavedMac>.from(_savedMacs);
                            if (index != null && index < updated.length) {
                              updated[index] = mac;
                            } else {
                              updated.insert(0, mac);
                            }
                            await YoseiPrefs.saveMacs(updated);
                            _loadPrefs();
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            _refreshHealth();
                          },
                          child: const Text(
                            'Save Mac',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _YoseiSettingsScreen(
          autoFit: _autoFit,
          edgeToEdge: _edgeToEdge,
          displayMode: _displayMode,
          density: _density,
          onChanged: () => _loadPrefs(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recentPeers = _allPeersLoader.peers
        .where((p) =>
            p.id.isNotEmpty &&
            !_savedMacs.any((m) => m.address.replaceAll(' ', '') == p.id))
        .take(8)
        .toList();

    return Scaffold(
      backgroundColor: YoseiColors.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: YoseiColors.bronze,
          backgroundColor: YoseiColors.card,
          onRefresh: () async {
            _allPeersLoader.getAllPeers();
            await _refreshHealth();
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              // Clean iOS Large Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text(
                              'YoseiDesk',
                              style: TextStyle(
                                color: YoseiColors.textPrimary,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.9,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Your Mac, shaped for iPhone',
                              style: TextStyle(
                                color: YoseiColors.textSecondary,
                                fontSize: 13.5,
                                letterSpacing: -0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _HeaderActionButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Add Mac',
                        onTap: () => _showAddOrEditMacSheet(),
                      ),
                      const SizedBox(width: 8),
                      _HeaderActionButton(
                        icon: Icons.qr_code_scanner_rounded,
                        tooltip: 'Scan QR',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => ScanPage()),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      _HeaderActionButton(
                        icon: Icons.tune_rounded,
                        tooltip: 'Settings',
                        onTap: _openSettings,
                      ),
                    ],
                  ),
                ),
              ),

              // Hero Saved Mac Cards
              if (_savedMacs.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, idx) {
                        final mac = _savedMacs[idx];
                        final health = _healthByAddress[mac.address];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _MacHeroCard(
                            mac: mac,
                            health: health,
                            checking: _checkingHealth,
                            displayMode: _displayMode,
                            onModeChanged: (m) async {
                              HapticFeedback.selectionClick();
                              await YoseiPrefs.setDisplayMode(m);
                              setState(() => _displayMode = m);
                            },
                            onConnect: () => _connectTo(mac.address),
                            onEdit: () => _showAddOrEditMacSheet(
                              existing: mac,
                              index: idx,
                            ),
                          ),
                        );
                      },
                      childCount: _savedMacs.length,
                    ),
                  ),
                ),

              // Quick Connect Bar (Direct IP or RustDesk ID)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'QUICK CONNECT',
                        style: TextStyle(
                          color: YoseiColors.textMuted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                        decoration: BoxDecoration(
                          color: YoseiColors.card,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: YoseiColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.terminal_rounded,
                              size: 18,
                              color: YoseiColors.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _quickAddressController,
                                style: const TextStyle(
                                  color: YoseiColors.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                                autocorrect: false,
                                enableSuggestions: false,
                                keyboardType: TextInputType.url,
                                textInputAction: TextInputAction.go,
                                onSubmitted: _connectTo,
                                decoration: const InputDecoration(
                                  hintText: 'Tailscale IP, LAN IP, or RustDesk ID',
                                  hintStyle: TextStyle(
                                    color: YoseiColors.textMuted,
                                    fontSize: 14,
                                  ),
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Material(
                              color: YoseiColors.bronze,
                              borderRadius: BorderRadius.circular(13),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(13),
                                onTap: () => _connectTo(_quickAddressController.text),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  child: Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 18,
                                    color: YoseiColors.primaryButtonFg,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Recent RustDesk Peers
              if (recentPeers.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
                    child: Text(
                      'RECENT DEVICES',
                      style: TextStyle(
                        color: YoseiColors.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, idx) {
                        final peer = recentPeers[idx];
                        final title = peer.alias.isNotEmpty
                            ? peer.alias
                            : (peer.hostname.isNotEmpty ? peer.hostname : peer.id);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _connectTo(peer.id),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: YoseiColors.card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: YoseiColors.border),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.06),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      peer.platform == 'Mac OS'
                                          ? Icons.laptop_mac_rounded
                                          : Icons.desktop_windows_rounded,
                                      size: 20,
                                      color: YoseiColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: YoseiColors.textPrimary,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          peer.id,
                                          style: const TextStyle(
                                            color: YoseiColors.textMuted,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: YoseiColors.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      childCount: recentPeers.length,
                    ),
                  ),
                ),
              ],

              // Subtle gesture guide footer
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: YoseiColors.bgElevated,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: YoseiColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Row(
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: YoseiColors.bronze,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Yosei Mode Ready',
                              style: TextStyle(
                                color: YoseiColors.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Auto-shapes a HiDPI virtual display on your Mac to match iPhone portrait or landscape. Use 3-finger swipes for Spaces & Mission Control, and 4-finger tap to toggle controls.',
                          style: TextStyle(
                            color: YoseiColors.textSecondary,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: YoseiColors.card,
            border: Border.all(color: YoseiColors.border),
          ),
          child: Icon(icon, size: 20, color: YoseiColors.textPrimary),
        ),
      ),
    );
  }
}

class _MacHeroCard extends StatelessWidget {
  final SavedMac mac;
  final HelperHealth? health;
  final bool checking;
  final YoseiDisplayMode displayMode;
  final ValueChanged<YoseiDisplayMode> onModeChanged;
  final VoidCallback onConnect;
  final VoidCallback onEdit;

  const _MacHeroCard({
    required this.mac,
    required this.health,
    required this.checking,
    required this.displayMode,
    required this.onModeChanged,
    required this.onConnect,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final helperOnline = health?.online == true;
    final displayTitle = (health != null && health!.hostname.isNotEmpty)
        ? health!.hostname
        : mac.name;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1A1D28),
            Color(0xFF12141C),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: helperOnline
              ? YoseiColors.bronze.withOpacity(0.32)
              : YoseiColors.borderStrong,
          width: 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: YoseiColors.bronzeSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: YoseiColors.bronze.withOpacity(0.35),
                  ),
                ),
                child: const Icon(
                  Icons.laptop_mac_rounded,
                  color: YoseiColors.bronze,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: YoseiColors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: helperOnline
                                ? YoseiColors.online
                                : (checking
                                    ? YoseiColors.bronze
                                    : YoseiColors.textMuted),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            helperOnline
                                ? 'Display Helper Ready · ${mac.address}'
                                : 'Direct IP · ${mac.address}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: helperOnline
                                  ? YoseiColors.online
                                  : YoseiColors.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onEdit,
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: YoseiColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Beside Your Mac vs Only This Screen segmented switch
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.28),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: YoseiColors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentButton(
                    label: 'Beside Your Mac',
                    selected: displayMode == YoseiDisplayMode.beside,
                    onTap: () => onModeChanged(YoseiDisplayMode.beside),
                  ),
                ),
                Expanded(
                  child: _SegmentButton(
                    label: 'Only This Screen',
                    selected: displayMode == YoseiDisplayMode.only,
                    onTap: () => onModeChanged(YoseiDisplayMode.only),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Primary Connect CTA
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: YoseiColors.primaryButtonBg,
                foregroundColor: YoseiColors.primaryButtonFg,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              onPressed: onConnect,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Connect',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(width: 6),
                  Icon(Icons.arrow_forward_rounded, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF262A38) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? YoseiColors.textPrimary
                : YoseiColors.textSecondary,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _YoseiSettingsScreen extends StatefulWidget {
  final bool autoFit;
  final bool edgeToEdge;
  final YoseiDisplayMode displayMode;
  final YoseiDensity density;
  final VoidCallback onChanged;

  const _YoseiSettingsScreen({
    required this.autoFit,
    required this.edgeToEdge,
    required this.displayMode,
    required this.density,
    required this.onChanged,
  });

  @override
  State<_YoseiSettingsScreen> createState() => _YoseiSettingsScreenState();
}

class _YoseiSettingsScreenState extends State<_YoseiSettingsScreen> {
  late bool _autoFit = widget.autoFit;
  late bool _edgeToEdge = widget.edgeToEdge;
  late YoseiDisplayMode _mode = widget.displayMode;
  late YoseiDensity _density = widget.density;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: YoseiColors.bg,
      appBar: AppBar(
        title: const Text('YoseiDesk Settings'),
        backgroundColor: YoseiColors.bg,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _sectionCard(
            title: 'Display & Fitting',
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                activeColor: YoseiColors.bronze,
                title: const Text(
                  'Auto-Shape Mac Display',
                  style: TextStyle(
                    color: YoseiColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  'Automatically create a HiDPI virtual display matching iPhone orientation',
                  style: TextStyle(color: YoseiColors.textSecondary, fontSize: 12.5),
                ),
                value: _autoFit,
                onChanged: (v) async {
                  setState(() => _autoFit = v);
                  await YoseiPrefs.setAutoFit(v);
                  widget.onChanged();
                },
              ),
              const Divider(color: YoseiColors.border),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                activeColor: YoseiColors.bronze,
                title: const Text(
                  'Edge-to-Edge Full Bleed',
                  style: TextStyle(
                    color: YoseiColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  'Extend Mac screen behind safe areas without black bars',
                  style: TextStyle(color: YoseiColors.textSecondary, fontSize: 12.5),
                ),
                value: _edgeToEdge,
                onChanged: (v) async {
                  setState(() => _edgeToEdge = v);
                  await YoseiPrefs.setEdgeToEdge(v);
                  widget.onChanged();
                },
              ),
              const Divider(color: YoseiColors.border),
              const SizedBox(height: 8),
              const Text(
                'Default Display Scale',
                style: TextStyle(
                  color: YoseiColors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: YoseiDensity.values.map((d) {
                  final sel = _density == d;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: d == YoseiDensity.compact ? 0 : 8,
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          setState(() => _density = d);
                          await YoseiPrefs.setDensity(d);
                          widget.onChanged();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: sel
                                ? YoseiColors.bronzeSoft
                                : YoseiColors.bgElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: sel ? YoseiColors.bronze : YoseiColors.border,
                            ),
                          ),
                          child: Text(
                            d.label,
                            style: TextStyle(
                              color: sel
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
              const SizedBox(height: 12),
              const Text(
                'Default Screen Mode',
                style: TextStyle(
                  color: YoseiColors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _SegmentButton(
                      label: 'Beside Your Mac',
                      selected: _mode == YoseiDisplayMode.beside,
                      onTap: () async {
                        setState(() => _mode = YoseiDisplayMode.beside);
                        await YoseiPrefs.setDisplayMode(_mode);
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SegmentButton(
                      label: 'Only This Screen',
                      selected: _mode == YoseiDisplayMode.only,
                      onTap: () async {
                        setState(() => _mode = YoseiDisplayMode.only);
                        await YoseiPrefs.setDisplayMode(_mode);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('RustDesk Settings')),
                    body: SettingsPage(),
                  ),
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: YoseiColors.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: YoseiColors.border),
              ),
              child: const Row(
                children: [
                  Icon(Icons.settings_applications_rounded,
                      color: YoseiColors.bronze),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Advanced RustDesk Settings',
                          style: TextStyle(
                            color: YoseiColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'ID/Relay server, codecs, security, account',
                          style: TextStyle(
                            color: YoseiColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: YoseiColors.textMuted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: YoseiColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: YoseiColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: YoseiColors.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}
