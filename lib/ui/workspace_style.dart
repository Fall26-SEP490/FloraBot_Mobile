import 'package:flutter/material.dart';
import 'brand.dart';
import 'common.dart';

/// Compact image header and the two-column action panel used across mobile roles.
class WorkspaceHero extends StatelessWidget {
  const WorkspaceHero({
    required this.title,
    required this.subtitle,
    this.image = BrandImages.hero,
    this.edgeToEdge = false,
    super.key,
  });
  final String title, subtitle, image;
  final bool edgeToEdge;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 142),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: forest,
      borderRadius: BorderRadius.circular(edgeToEdge ? 0 : 24),
    ),
    child: Stack(
      alignment: Alignment.centerLeft,
      children: [
        Positioned.fill(
          child: Image.asset(
            image,
            fit: BoxFit.cover,
            alignment: const Alignment(.4, -.25),
            excludeFromSemantics: true,
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xF2124034), Color(0x66124034)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFDDEBDD), fontSize: 12),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class WorkspaceActions extends StatelessWidget {
  const WorkspaceActions({
    required this.actions,
    this.edgeToEdge = false,
    super.key,
  });
  final bool edgeToEdge;
  final List<({IconData icon, String label, VoidCallback onTap})> actions;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(edgeToEdge ? 0 : 20),
      border: edgeToEdge ? null : Border.all(color: const Color(0xFFE2EAE5)),
    ),
    padding: const EdgeInsets.all(6),
    child: LayoutBuilder(
      builder: (context, bounds) => Wrap(
        children: [
          for (final action in actions)
            SizedBox(
              width: bounds.maxWidth / 2,
              child: InkWell(
                onTap: action.onTap,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDF5F1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(action.icon, size: 21, color: forest),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          action.label,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            color: forest,
                            fontWeight: FontWeight.w600,
                          ),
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
  );
}
