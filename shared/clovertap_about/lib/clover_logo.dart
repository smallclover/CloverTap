import 'package:flutter/material.dart';

class CloverLogo extends StatelessWidget {
  const CloverLogo({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 22,
    height: 21,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        for (final angle in [-.2793, 1.7802, 3.8921])
          Positioned(
            top: -1,
            left: 3,
            child: Transform.rotate(
              alignment: Alignment.bottomRight,
              angle: angle,
              child: Container(
                height: 13,
                width: 10,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(7),
                    topRight: Radius.circular(7),
                    bottomRight: Radius.circular(2),
                    bottomLeft: Radius.circular(7),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
