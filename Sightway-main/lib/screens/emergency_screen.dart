import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../services/bluetooth_service.dart';
import 'style.dart';

class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({super.key, required this.stick});
  final Stick stick;
  @override
  State<EmergencyScreen> createState() => _EmergencyState();
}

class _EmergencyState extends State<EmergencyScreen> {
  String? link, error;
  bool busy = false;
  Position? fix;
  VoidCallback? settings;
  Timer? _clear;
  Future<void> _location() async {
    _clear?.cancel();
    setState(() {
      busy = true;
      link = error = null;
      fix = null;
      settings = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        settings = Geolocator.openLocationSettings;
        throw 'Turn on phone location and try again.';
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && mounted) {
        p = await Geolocator.requestPermission();
      }
      if (p != LocationPermission.whileInUse &&
          p != LocationPermission.always) {
        if (p == LocationPermission.deniedForever) {
          settings = Geolocator.openAppSettings;
        }
        throw 'Allow location access to create a map link.';
      }
      if (!mounted) return;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      if (DateTime.now().difference(position.timestamp).abs() >
          const Duration(minutes: 1)) {
        throw 'That location is out of date. Try again.';
      }
      fix = position;
      link =
          'https://www.google.com/maps?q=${position.latitude},${position.longitude}';
      _clear = Timer(const Duration(minutes: 1), () {
        if (mounted) {
          setState(() {
            link = null;
            fix = null;
          });
        }
      });
    } catch (e) {
      error = e is String
          ? e
          : 'Location unavailable. Check GPS and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    _clear?.cancel();
    super.dispose();
  }

  void _setup() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('Emergency Setup'),
      content: const Text(
        'Your stick manages emergency contacts. Ask the person who set it up to configure recipients and enable network delivery on the stick.\n\nPair the stick and check its SOS status here. The physical SOS button triggers the alert. The phone cannot send an SOS request or edit recipients over Bluetooth.\n\nServer acceptance does not confirm that anyone saw the message.',
        style: body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.stick,
    builder: (ctx, _) {
      final r = widget.stick.reading;
      return PageShell('Emergency Assistance', [
        card([
          Row(
            children: [
              badge(Icons.sos_rounded, color: red, fill: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: heading('Emergency Support')),
            ],
          ),
          gap,
          const Text(
            'Press the SOS button on your stick to request help. The phone only displays updates.',
            style: body,
          ),
          gap,
          Semantics(
            liveRegion: true,
            child: Text(
              r?.emergency ?? 'No recent SOS data',
              style: strong.copyWith(color: red),
            ),
          ),
          if (r != null && !r.legacy) ...[
            if (r.event != 0)
              metric(
                'Request ID',
                r.event.toRadixString(16).toUpperCase().padLeft(8, '0'),
              ),
            metric('Pending requests', '${r.pending}'),
            metric('Stick GPS', r.gps ? 'Recent fix' : 'No recent fix'),
            if (r.storageError) info('Stick storage error.', warning: true),
          ],
        ], color: rose),
        sectionLabel('GPS Location'),
        card([
          const Text('Phone location', style: strong),
          small,
          const Text(
            'Copy your map link to share it yourself. This does not change the GPS location on your stick.',
            style: note,
          ),
          gap,
          action(
            busy ? 'Getting Location…' : 'Get Current Location',
            Icons.my_location_rounded,
            busy ? null : _location,
          ),
          if (error != null) ...[
            gap,
            Semantics(liveRegion: true, child: info(error!, warning: true)),
          ],
          if (settings != null)
            TextButton(
              onPressed: settings,
              child: const Text('Open Android Settings'),
            ),
          if (link != null && fix != null) ...[
            rule,
            metric('Latitude', fix!.latitude.toStringAsFixed(6)),
            metric('Longitude', fix!.longitude.toStringAsFixed(6)),
            metric('Estimated accuracy', '±${fix!.accuracy.round()} m'),
            small,
            SelectableText(link!, style: note),
            gap,
            action('Copy Map Link', Icons.copy_rounded, () async {
              try {
                await Clipboard.setData(ClipboardData(text: link!));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Map link copied')),
                  );
                }
              } catch (_) {
                if (mounted) {
                  setState(
                    () => error = 'Select the link to copy it manually.',
                  );
                }
              }
            }, outline: true),
          ],
        ]),
        sectionLabel('Emergency Contacts'),
        card([
          const Text(
            'Recipients are configured on your stick. Sightway cannot view or change their names or numbers.',
            style: body,
          ),
          if (r != null && r.accepted != 0) ...[
            gap,
            Text(
              'Server accepted recipient slots ${[for (int i = 0; i < 3; i++)
                if (r.accepted & (1 << i) != 0) i + 1].join(', ')}.',
              style: strong,
            ),
            small,
            const Text('Receipt is not confirmed.', style: note),
          ],
          gap,
          action(
            'Emergency Setup',
            Icons.shield_outlined,
            _setup,
            outline: true,
          ),
        ]),
      ]);
    },
  );
}
