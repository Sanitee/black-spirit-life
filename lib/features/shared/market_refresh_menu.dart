import 'package:flutter/material.dart';

import '../../data/market/daily_market_snapshot.dart';
import '../../domain/market/shared_market_models.dart';
import '../../visual/visual.dart';

class MarketConfirmationScope extends InheritedWidget {
  const MarketConfirmationScope({
    required this.onConfirmed,
    required super.child,
    super.key,
  });
  final void Function(String message, String region) onConfirmed;
  @override
  bool updateShouldNotify(MarketConfirmationScope oldWidget) =>
      onConfirmed != oldWidget.onConfirmed;
}

void showMarketRefreshFeedback(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
  );
}

void confirmMarketSnapshot(
  BuildContext context,
  String region,
  DailyMarketSnapshot? file,
) {
  final name = region.toUpperCase();
  if (file != null && !file.fromCache) {
    confirmMarketAction(context, 'GitHub prices applied', name);
    return;
  }
  final message = file == null
      ? 'No GitHub prices applied for $name'
      : 'GitHub unavailable · using saved $name prices';
  showMarketRefreshFeedback(context, message);
}

void confirmMarketAction(BuildContext context, String message, String region) {
  final scope = context
      .getInheritedWidgetOfExactType<MarketConfirmationScope>();
  if (scope != null) {
    scope.onConfirmed(message, region.toUpperCase());
  } else {
    showMarketRefreshFeedback(context, '$message · ${region.toUpperCase()}');
  }
}

enum _RefreshAction { recalculate, github, live }

class MarketRefreshMenu extends StatelessWidget {
  const MarketRefreshMenu({
    super.key,
    required this.onSelected,
    required this.tooltip,
    required this.snapshotTime,
    this.icon = const Icon(Icons.refresh_rounded, size: 20),
    this.liveEnabled = true,
    this.onRecalculate,
    this.recalculateEnabled = true,
  });

  final ValueChanged<MarketRefreshSource> onSelected;
  final String tooltip;
  final Future<MarketSnapshotTime?> Function() snapshotTime;
  final Widget icon;
  final bool liveEnabled;
  final VoidCallback? onRecalculate;
  final bool recalculateEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = context.visualTheme;
    final palette = theme.palette;
    PopupMenuItem<_RefreshAction> option(
      _RefreshAction action,
      IconData icon,
      String title, [
      Widget? time,
    ]) {
      final enabled = switch (action) {
        _RefreshAction.recalculate => recalculateEnabled,
        _RefreshAction.github => true,
        _RefreshAction.live => liveEnabled,
      };
      return PopupMenuItem(
        value: action,
        enabled: enabled,
        height: kMinInteractiveDimension,
        child: Row(
          children: [
            Icon(
              icon,
              size: 19,
              color: enabled ? palette.primary : palette.textMuted,
            ),
            const SizedBox(width: 14),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.typography.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  ?time,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return TooltipVisibility(
      visible: tooltip.contains('\n'),
      child: PopupMenuButton<_RefreshAction>(
        tooltip: tooltip,
        icon: icon,
        position: PopupMenuPosition.under,
        offset: const Offset(0, 5),
        color: palette.surfaceInset,
        elevation: 5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(color: palette.trim),
        ),
        constraints: const BoxConstraints(minWidth: 222, maxWidth: 270),
        onSelected: (action) => switch (action) {
          _RefreshAction.recalculate => onRecalculate?.call(),
          _RefreshAction.github => onSelected(MarketRefreshSource.github),
          _RefreshAction.live => onSelected(MarketRefreshSource.live),
        },
        itemBuilder: (_) => [
          if (onRecalculate != null)
            option(
              _RefreshAction.recalculate,
              Icons.calculate_outlined,
              'Recalculate picks',
            ),
          option(
            _RefreshAction.github,
            Icons.cloud_download_outlined,
            'Refresh from GitHub',
            FutureBuilder<MarketSnapshotTime?>(
              future: snapshotTime(),
              builder: (_, result) {
                final time = result.data;
                if (time == null) return const SizedBox.shrink();
                final label = switch (time.status) {
                  MarketFileStatus.available => 'Available',
                  MarketFileStatus.applied => 'Applied',
                  MarketFileStatus.downloaded => 'Downloaded',
                };
                return Text(
                  '$label ${formatMarketReadingTime(time.at)}',
                  style: theme.typography.meta.copyWith(
                    color: palette.textMuted,
                  ),
                );
              },
            ),
          ),
          option(_RefreshAction.live, Icons.sync_rounded, 'Check live market'),
        ],
      ),
    );
  }
}
