// lib/widgets/viewer_status_chip.dart
// Small on-screen status line for the 3D viewers ("Opening viewer...",
// "Preparing model 45%", or an exact error). Drawn by Flutter on top of the
// WebView so it stays visible even when the WebView renders nothing.

import 'package:flutter/material.dart';

class ViewerStatusChip extends StatelessWidget {
  final String text;

  const ViewerStatusChip({super.key, required this.text});

  bool get _isError {
    final t = text.toLowerCase();
    return t.contains('error') || t.contains('failed');
  }

  @override
  Widget build(BuildContext context) {
    final isError = _isError;
    return Align(
      alignment: Alignment.bottomLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xE6141E38),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isError ? const Color(0xFFEF4444) : const Color(0xFF334155),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isError)
              const Icon(Icons.error_outline, size: 14, color: Color(0xFFEF4444))
            else
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: Color(0xFF94A3B8)),
              ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: isError ? const Color(0xFFFCA5A5) : const Color(0xFFCBD5E1),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
