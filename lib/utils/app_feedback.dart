import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../config/brand.dart';
import '../services/api_service.dart';

class AppFeedback {
  // Harmonized palette matching Brand.primary (#8f7c74) & Brand.secondary (#b7a5a5)
  static const Color _successColor = Color(0xFF4F6F52); // muted sage green
  static const Color _warningColor = Color(0xFF9A6B2F); // warm ochre
  static const Duration defaultDuration = Duration(seconds: 5);

  static OverlayEntry? _activeToastEntry;
  static bool _armedForNavigationDismiss = false;

  /// Attach to `MaterialApp.navigatorObservers` so any subsequent route transition
  /// (push, pop, replace, remove) automatically dismisses an active top toast.
  static final NavigatorObserver navigatorObserver = _AppFeedbackNavigatorObserver();

  static void dismissCurrent() {
    _armedForNavigationDismiss = false;
    final entry = _activeToastEntry;
    _activeToastEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  static void _dismissOnNavigation() {
    if (_armedForNavigationDismiss) {
      dismissCurrent();
    }
  }

  /// Translates technical exceptions into brief, clear German user messages
  /// and logs full technical details only in debug builds.
  static String formatError(
    Object error, {
    StackTrace? stackTrace,
    String? contextLabel,
  }) {
    if (kDebugMode) {
      final tag = contextLabel != null ? '[$contextLabel] ' : '';
      if (error is ApiException) {
        debugPrint(
          '${tag}ApiException(status=${error.statusCode}, code=${error.code}): ${error.message}',
        );
      } else {
        debugPrint('$tag${error.runtimeType}: $error');
      }
      if (stackTrace != null) {
        debugPrintStack(stackTrace: stackTrace, maxFrames: 6);
      }
    }

    if (error is AuthException) {
      return error.message.isNotEmpty
          ? error.message
          : 'Sitzung abgelaufen. Bitte erneut anmelden.';
    }

    if (error is ApiException) {
      if (error.message.trim().isNotEmpty) {
        return error.message.trim();
      }
      return _messageForCode(error.code) ?? 'Anfrage fehlgeschlagen. Bitte erneut versuchen.';
    }

    if (error is SocketException) {
      return 'Keine Internetverbindung. Bitte Netz prüfen.';
    }

    if (error is TimeoutException) {
      return 'Zeitüberschreitung – Server antwortet nicht.';
    }

    if (error is http.ClientException) {
      return 'Verbindung zum Server fehlgeschlagen.';
    }

    if (error is FormatException) {
      return 'Ungültige Antwort vom Server erhalten.';
    }

    return 'Ein unerwarteter Fehler ist aufgetreten.';
  }

  static String? _messageForCode(String? code) {
    switch (code) {
      case 'slot_exclusive_conflict':
        return 'Zeitraum ist bereits exklusiv belegt.';
      case 'slot_capacity_full':
        return 'Maximale Belegung in diesem Zeitraum erreicht.';
      case 'slot_past_date':
        return 'Startzeit darf nicht in der Vergangenheit liegen.';
      case 'duty_already_claimed':
        return 'Dieser Tag wurde bereits von jemand anderem übernommen.';
      case 'duty_past_date':
        return 'Vergangene Tage können nicht gebucht oder geändert werden.';
      case 'invalid_credentials':
        return 'E-Mail oder Passwort falsch.';
      case 'invalid_registration_code':
        return 'Ungültiger Registrierungs-Code.';
      case 'token_expired':
        return 'Sitzung abgelaufen. Bitte erneut anmelden.';
      default:
        return null;
    }
  }

  static bool isConflictError(Object error) {
    if (error is ApiException) {
      return error.statusCode == 409 ||
          error.code == 'slot_exclusive_conflict' ||
          error.code == 'slot_capacity_full' ||
          error.code == 'slot_past_date' ||
          error.code == 'duty_already_claimed' ||
          error.code == 'duty_past_date';
    }
    return false;
  }

  /// Green top floating notification for successful actions.
  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = defaultDuration,
  }) {
    _showTopToast(
      context,
      message: message,
      backgroundColor: _successColor,
      foregroundColor: Colors.white,
      icon: Icons.check_circle_outline,
      duration: duration,
    );
  }

  /// Warm amber top floating notification for validation or non-blocking warnings.
  static void showWarning(
    BuildContext context,
    String message, {
    Duration duration = defaultDuration,
  }) {
    _showTopToast(
      context,
      message: message,
      backgroundColor: _warningColor,
      foregroundColor: Colors.white,
      icon: Icons.warning_amber_rounded,
      duration: duration,
    );
  }

  /// Theme error top floating notification with automatic error formatting and optional retry action.
  static void showError(
    BuildContext context,
    Object error, {
    String? actionLabel,
    VoidCallback? onAction,
    StackTrace? stackTrace,
    String? contextLabel,
    Duration duration = defaultDuration,
  }) {
    final msg = error is String
        ? error
        : formatError(error, stackTrace: stackTrace, contextLabel: contextLabel);
    final scheme = Theme.of(context).colorScheme;
    _showTopToast(
      context,
      message: msg,
      backgroundColor: scheme.error,
      foregroundColor: scheme.onError,
      icon: Icons.error_outline,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }

  static void _showTopToast(
    BuildContext context, {
    required String message,
    required Color backgroundColor,
    required Color foregroundColor,
    required IconData icon,
    required Duration duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    dismissCurrent();

    final topInset = MediaQuery.of(context).padding.top;
    final hasAppBar = Scaffold.maybeOf(context)?.hasAppBar ?? false;
    final topOffset = topInset + (hasAppBar ? kToolbarHeight + 8 : 8);

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopToastOverlay(
        topOffset: topOffset,
        message: message,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        icon: icon,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
        onDismissed: () {
          if (_activeToastEntry == entry) {
            _activeToastEntry = null;
            _armedForNavigationDismiss = false;
          }
          if (entry.mounted) {
            entry.remove();
          }
        },
      ),
    );

    _activeToastEntry = entry;
    _armedForNavigationDismiss = false;
    overlay.insert(entry);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_activeToastEntry == entry) {
        _armedForNavigationDismiss = true;
      }
    });
  }

  /// Blocking themed AlertDialog for booking conflicts (409) or critical issues.
  static Future<void> showConflictDialog(
    BuildContext context, {
    String title = 'Zeitraum nicht verfügbar',
    required String message,
    String confirmLabel = 'Verstanden',
  }) async {
    final scheme = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.event_busy, color: scheme.error, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(message, style: const TextStyle(height: 1.4)),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Brand.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(c),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  /// Informational popup highlighting when 3 or more bookings already overlap the chosen timeslot.
  /// Returns `true` if the user chooses to proceed anyway.
  static Future<bool> showOccupancyInfoDialog(
    BuildContext context, {
    required int existingCount,
    bool isSerial = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _warningColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.groups_rounded, color: _warningColor, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Hinweis zur Auslastung',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          isSerial
              ? 'In mindestens einem gewählten Zeitraum bestehen bereits $existingCount gleichzeitige Buchungen. Möchten Sie trotzdem buchen?'
              : 'In diesem Zeitraum bestehen bereits $existingCount gleichzeitige Buchungen. Möchten Sie trotzdem buchen?',
          style: const TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Abbrechen'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Brand.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Trotzdem buchen'),
          ),
        ],
      ),
    );
    return result == true;
  }
}

class _TopToastOverlay extends StatefulWidget {
  final double topOffset;
  final String message;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismissed;

  const _TopToastOverlay({
    required this.topOffset,
    required this.message,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
    required this.duration,
    required this.onDismissed,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_TopToastOverlay> createState() => _TopToastOverlayState();
}

class _AppFeedbackNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppFeedback._dismissOnNavigation();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppFeedback._dismissOnNavigation();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppFeedback._dismissOnNavigation();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    AppFeedback._dismissOnNavigation();
  }
}

class _TopToastOverlayState extends State<_TopToastOverlay> with WidgetsBindingObserver {
  final GlobalKey _toastKey = GlobalKey();
  Timer? _timer;
  bool _dismissed = false;
  bool _listenersAttached = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _dismiss);
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handleGlobalPointerEvent);
    _listenersAttached = true;
  }

  @override
  void dispose() {
    _cleanupListeners();
    super.dispose();
  }

  void _cleanupListeners() {
    _timer?.cancel();
    _timer = null;
    if (_listenersAttached) {
      _listenersAttached = false;
      WidgetsBinding.instance.removeObserver(this);
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_handleGlobalPointerEvent);
    }
  }

  void _handleGlobalPointerEvent(PointerEvent event) {
    if (_dismissed || event is! PointerDownEvent) return;
    final renderObject = _toastKey.currentContext?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      final toastRect = renderObject.localToGlobal(Offset.zero) & renderObject.size;
      if (toastRect.contains(event.position)) {
        // Allow tapping close/action buttons or swiping the toast itself
        return;
      }
    }
    _dismiss();
  }

  @override
  Future<bool> didPopRoute() async {
    _dismiss();
    return false;
  }

  void _dismiss() {
    if (_dismissed) return;
    _dismissed = true;
    _cleanupListeners();
    widget.onDismissed();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: widget.topOffset,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: Colors.transparent,
          child: Dismissible(
            key: ValueKey('${widget.message}_${widget.topOffset}'),
            direction: DismissDirection.up,
            onDismissed: (_) => _dismiss(),
            child: Container(
              key: _toastKey,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: widget.backgroundColor,
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, color: widget.foregroundColor, size: 20),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        color: widget.foregroundColor,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (widget.actionLabel != null && widget.onAction != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: widget.foregroundColor,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        _dismiss();
                        widget.onAction!();
                      },
                      child: Text(
                        widget.actionLabel!,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: _dismiss,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.close, color: widget.foregroundColor, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
