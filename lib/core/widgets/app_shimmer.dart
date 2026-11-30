import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// Loading skeletons shown in place of full-page / section spinners.
/// Small spinners inside buttons and attachments stay as they are.

const _base = Color(0xFFE6E8EC);
const _highlight = Color(0xFFF5F6F8);

/// Wraps [child] in the app's shimmer effect. Children should be [ShimmerBox]es.
class AppShimmer extends StatelessWidget {
  const AppShimmer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: _base,
      highlightColor: _highlight,
      period: const Duration(milliseconds: 1200),
      child: child,
    );
  }
}

/// A solid placeholder block; the shimmer paints over it.
class ShimmerBox extends StatelessWidget {
  const ShimmerBox({super.key, this.width, required this.height, this.radius = 8, this.circle = false});

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: circle ? height : width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// Builds [count] skeleton items in a non-scrolling column, so it fits both
/// inside scroll views and as a whole page body.
class _ShimmerColumn extends StatelessWidget {
  const _ShimmerColumn({required this.count, required this.item, this.padding, this.spacing = 12});

  final int count;
  final Widget item;
  final EdgeInsetsGeometry? padding;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return AppShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding ?? const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) SizedBox(height: spacing),
              item,
            ],
          ],
        ),
      ),
    );
  }
}

/// Cards like ticket / invoice / package cards.
class ShimmerCardList extends StatelessWidget {
  const ShimmerCardList({super.key, this.count = 4, this.padding, this.cardHeight = 150});

  final int count;
  final EdgeInsetsGeometry? padding;
  final double cardHeight;

  @override
  Widget build(BuildContext context) {
    return _ShimmerColumn(
      count: count,
      padding: padding,
      item: Container(
        height: cardHeight,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.white, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ShimmerBox(width: 90, height: 14),
                Spacer(),
                ShimmerBox(width: 110, height: 26, radius: 13),
              ],
            ),
            SizedBox(height: 16),
            ShimmerBox(width: 180, height: 14),
            SizedBox(height: 10),
            ShimmerBox(width: 120, height: 12),
            Spacer(),
            ShimmerBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// Rows with an avatar and two lines (conversations, simple lists).
class ShimmerTileList extends StatelessWidget {
  const ShimmerTileList({super.key, this.count = 6, this.padding});

  final int count;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return _ShimmerColumn(
      count: count,
      padding: padding,
      spacing: 18,
      item: const Row(
        children: [
          ShimmerBox(height: 48, circle: true),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerBox(width: 140, height: 14),
                SizedBox(height: 8),
                ShimmerBox(height: 12),
              ],
            ),
          ),
          SizedBox(width: 16),
          ShimmerBox(width: 40, height: 12),
        ],
      ),
    );
  }
}

/// Chat bubbles alternating sides.
class ShimmerChat extends StatelessWidget {
  const ShimmerChat({super.key, this.count = 7});

  final int count;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return AppShimmer(
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        itemCount: count,
        itemBuilder: (_, i) {
          final mine = i.isOdd;
          final w = width * (i % 3 == 0 ? 0.62 : (i % 3 == 1 ? 0.45 : 0.55));
          return Align(
            alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: ShimmerBox(width: w, height: i % 3 == 0 ? 58 : 42, radius: 14),
            ),
          );
        },
      ),
    );
  }
}

/// Label / value rows (ticket details, profile).
class ShimmerDetails extends StatelessWidget {
  const ShimmerDetails({super.key, this.rows = 8, this.padding});

  final int rows;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return _ShimmerColumn(
      count: rows,
      padding: padding,
      spacing: 18,
      item: const Row(
        children: [
          ShimmerBox(width: 90, height: 13),
          Spacer(),
          ShimmerBox(width: 130, height: 13),
        ],
      ),
    );
  }
}

/// Timeline entries (ticket update log).
class ShimmerTimeline extends StatelessWidget {
  const ShimmerTimeline({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return _ShimmerColumn(
      count: count,
      padding: const EdgeInsets.symmetric(vertical: 8),
      spacing: 20,
      item: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShimmerBox(height: 40, circle: true),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerBox(width: 150, height: 14),
                SizedBox(height: 8),
                ShimmerBox(width: 80, height: 20, radius: 10),
                SizedBox(height: 10),
                ShimmerBox(height: 64, radius: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of summary boxes (home ticket summary).
class ShimmerSummaryRow extends StatelessWidget {
  const ShimmerSummaryRow({super.key, this.count = 4, this.height = 150});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    return AppShimmer(
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: ShimmerBox(height: height, radius: 12)),
          ],
        ],
      ),
    );
  }
}

/// A full block of text lines (FAQ, policy pages).
class ShimmerParagraphs extends StatelessWidget {
  const ShimmerParagraphs({super.key, this.count = 4, this.padding});

  final int count;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return _ShimmerColumn(
      count: count,
      padding: padding,
      spacing: 14,
      item: const ShimmerBox(height: 56, radius: 12),
    );
  }
}
