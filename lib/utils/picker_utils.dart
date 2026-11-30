import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../config/brand.dart';

const int kMinBookingHour = 6;
const int kMaxBookingHour = 22;
const List<int> kBookingHours = [
  6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22,
];
const List<int> kBookingMinutes = [0, 15, 30, 45];

/// Clamps any [TimeOfDay] into the allowed booking window (06:00–22:00)
/// and snaps minutes to 00, 15, 30, or 45 (with 22 always forced to 22:00).
TimeOfDay clampBookingTime(TimeOfDay time) {
  int hour = time.hour;
  int quarter = ((time.minute + 7) ~/ 15) * 15;
  if (quarter == 60) {
    quarter = 0;
    hour += 1;
  }

  if (hour < kMinBookingHour) {
    return const TimeOfDay(hour: kMinBookingHour, minute: 0);
  }
  if (hour >= kMaxBookingHour) {
    return const TimeOfDay(hour: kMaxBookingHour, minute: 0);
  }
  return TimeOfDay(hour: hour, minute: quarter);
}

/// Reusable wheel-based ("key lock") time picker restricted to 06:00–22:00 in 15-minute steps.
/// When hour 22 is selected, minutes automatically snap to 00.
class BookingTimeWheelPicker extends StatefulWidget {
  final TimeOfDay initial;
  final ValueChanged<TimeOfDay> onChanged;
  final String maxHourHint;
  final double wheelHeight;

  const BookingTimeWheelPicker({
    super.key,
    required this.initial,
    required this.onChanged,
    this.maxHourHint = 'Buchungen sind bis maximal 22:00 Uhr möglich.',
    this.wheelHeight = 168,
  });

  @override
  State<BookingTimeWheelPicker> createState() => _BookingTimeWheelPickerState();
}

class _BookingTimeWheelPickerState extends State<BookingTimeWheelPicker> {
  late int _hourIndex;
  late int _minuteIndex;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;

  int get _selectedHour => kBookingHours[_hourIndex];
  int get _selectedMinute => _selectedHour == kMaxBookingHour ? 0 : kBookingMinutes[_minuteIndex];

  @override
  void initState() {
    super.initState();
    final clamped = clampBookingTime(widget.initial);
    _hourIndex = kBookingHours.indexOf(clamped.hour).clamp(0, kBookingHours.length - 1);
    _minuteIndex = _selectedHour == kMaxBookingHour
        ? 0
        : kBookingMinutes.indexOf(clamped.minute).clamp(0, kBookingMinutes.length - 1);

    _hourController = FixedExtentScrollController(initialItem: _hourIndex);
    _minuteController = FixedExtentScrollController(initialItem: _minuteIndex);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  void _emitCurrent() {
    widget.onChanged(TimeOfDay(hour: _selectedHour, minute: _selectedMinute));
  }

  void _onHourChanged(int newIndex) {
    setState(() {
      _hourIndex = newIndex;
      if (kBookingHours[newIndex] == kMaxBookingHour && _minuteIndex != 0) {
        _minuteIndex = 0;
        _minuteController.animateToItem(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
    _emitCurrent();
  }

  void _onMinuteChanged(int newIndex) {
    if (_selectedHour == kMaxBookingHour && newIndex != 0) {
      setState(() => _minuteIndex = 0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedHour == kMaxBookingHour && _minuteController.hasClients) {
          _minuteController.animateToItem(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
      _emitCurrent();
      return;
    }
    setState(() => _minuteIndex = newIndex);
    _emitCurrent();
  }

  @override
  Widget build(BuildContext context) {
    final selectionOverlay = Container(
      decoration: BoxDecoration(
        color: Brand.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.symmetric(
          horizontal: BorderSide(color: Brand.primary.withValues(alpha: 0.45), width: 1.2),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        SizedBox(
          height: widget.wheelHeight,
          child: Row(
            children: [
              Expanded(
                child: CupertinoPicker(
                  key: const Key('hour_wheel'),
                  scrollController: _hourController,
                  itemExtent: 42,
                  magnification: 1.15,
                  useMagnifier: true,
                  squeeze: 1.15,
                  selectionOverlay: selectionOverlay,
                  onSelectedItemChanged: _onHourChanged,
                  children: kBookingHours
                      .map(
                        (h) => Center(
                          child: Text(
                            h.toString().padLeft(2, '0'),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(
                width: 24,
                child: Center(
                  child: Text(
                    ':',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                ),
              ),
              Expanded(
                child: CupertinoPicker(
                  key: const Key('minute_wheel'),
                  scrollController: _minuteController,
                  itemExtent: 42,
                  magnification: 1.15,
                  useMagnifier: true,
                  squeeze: 1.15,
                  selectionOverlay: selectionOverlay,
                  onSelectedItemChanged: _onMinuteChanged,
                  children: kBookingMinutes.map((m) {
                    final disabled = _selectedHour == kMaxBookingHour && m != 0;
                    return Center(
                      child: Text(
                        m.toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: disabled ? Colors.black26 : Colors.black87,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        if (_selectedHour == kMaxBookingHour) ...[
          const SizedBox(height: 8),
          Text(
            widget.maxHourHint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Brand.primary, fontWeight: FontWeight.w500),
          ),
        ],
      ],
    );
  }
}

/// Wheel-based ("key lock") time picker dialog restricted to 06:00–22:00 in 15-minute steps.
/// When hour 22 is selected, minutes automatically snap to 00.
Future<TimeOfDay?> showNumericTimePicker({
  required BuildContext context,
  required String title,
  required TimeOfDay initial,
  String maxHourHint = 'Buchungen sind bis maximal 22:00 Uhr möglich.',
  String cancelLabel = 'Zurück',
  String confirmLabel = 'Weiter',
}) {
  return showDialog<TimeOfDay>(
    context: context,
    builder: (c) => _WheelTimePickerDialog(
      title: title,
      initial: clampBookingTime(initial),
      maxHourHint: maxHourHint,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
    ),
  );
}

class _WheelTimePickerDialog extends StatefulWidget {
  final String title;
  final TimeOfDay initial;
  final String maxHourHint;
  final String cancelLabel;
  final String confirmLabel;

  const _WheelTimePickerDialog({
    required this.title,
    required this.initial,
    required this.maxHourHint,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  @override
  State<_WheelTimePickerDialog> createState() => _WheelTimePickerDialogState();
}

class _WheelTimePickerDialogState extends State<_WheelTimePickerDialog> {
  late TimeOfDay _selectedTime;

  @override
  void initState() {
    super.initState();
    _selectedTime = clampBookingTime(widget.initial);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(widget.title),
      content: SizedBox(
        width: 240,
        child: BookingTimeWheelPicker(
          initial: _selectedTime,
          maxHourHint: widget.maxHourHint,
          onChanged: (t) => _selectedTime = t,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.cancelLabel),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Brand.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(context, _selectedTime),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
