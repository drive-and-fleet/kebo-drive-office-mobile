import 'package:flutter/material.dart';

import 'theme.dart';

/// The web's Hungarian labels for domain codes (`kebo-drive-management-web/src/app/core/labels.ts`).
const _labels = <String, String>{
  'REQUESTED': 'Egyeztetés alatt', 'ACCEPTED': 'Elfogadva', 'REJECTED': 'Elutasítva',
  'WITHDRAWN': 'Visszavonva', 'IN_PROGRESS': 'Folyamatban',
  'READY_FOR_SERVICE_REVIEW': 'Szolgálati ellenőrzésre', 'COMPLETED': 'Teljesítve', 'PARTIALLY_COMPLETED': 'Részben teljesült',
  'DELIVERY_FAILED': 'Meghiúsult',
  'PLANNED': 'Tervezett', 'ASSIGNED': 'Kiosztva', 'CANCELLED': 'Lemondva',
  'PENDING': 'Jóváhagyásra vár', 'ACTIVE': 'Aktív', 'SUSPENDED': 'Felfüggesztve',
  'DRAFT': 'Piszkozat', 'SYNCED': 'Szinkronizálva', 'SUPERSEDED': 'Sofőri jegyzőkönyv váltotta ki',
  'INACTIVE': 'Inaktív', 'READY': 'Kész', 'APPROVED': 'Jóváhagyva',
  'PICKUP': 'Felvétel', 'DROPOFF': 'Leadás', 'INTERMEDIATE': 'Köztes', 'WAIT': 'Várakozás (körfuvar)',
  'OUTBOUND': 'Odaút', 'RETURN': 'Visszaút',
  'PLATFORM_ADMIN': 'Rendszeradminisztrátor', 'SERVICE_ADMIN': 'Szolgálat admin', 'DRIVER': 'Sofőr',
};

String label(String? code) {
  final raw = (code ?? '').trim();
  if (raw.isEmpty) return '';
  return raw.split(',').map((p) => _labels[p.trim().toUpperCase()] ?? p.trim()).join(', ');
}

/// The web's signal families (`core/status.ts`): hue names the family, fill the weight.
enum Signal { amberSolid, amber, blue, green, greenSolid, redSolid, red, neutral }

const _signals = <String, Signal>{
  'REQUESTED': Signal.amberSolid, 'PENDING': Signal.amberSolid, 'READY_FOR_SERVICE_REVIEW': Signal.amberSolid,
  'PLANNED': Signal.amber,
  'ASSIGNED': Signal.blue, 'IN_PROGRESS': Signal.blue,
  'ACCEPTED': Signal.green, 'ACTIVE': Signal.green, 'APPROVED': Signal.green,
  'COMPLETED': Signal.greenSolid, 'PARTIALLY_COMPLETED': Signal.amberSolid, 'DELIVERY_FAILED': Signal.redSolid,
  'SYNCED': Signal.greenSolid, 'READY': Signal.greenSolid,
  'REJECTED': Signal.redSolid, 'SUSPENDED': Signal.redSolid,
  'CANCELLED': Signal.red, 'WITHDRAWN': Signal.red,
  'DRAFT': Signal.neutral, 'INACTIVE': Signal.neutral, 'SUPERSEDED': Signal.neutral,
};

Signal signalOf(String? code) => _signals[(code ?? '').toUpperCase()] ?? Signal.neutral;

/// (text, fill, border) for a signal, as the web's `.status.is-*` classes.
(Color, Color, Color) signalColors(Signal s) => switch (s) {
      Signal.amberSolid => (Colors.white, AppColors.signalAmber, AppColors.signalAmber),
      Signal.amber => (AppColors.signalAmber, AppColors.tintAmber, AppColors.signalAmber),
      Signal.blue => (AppColors.signalBlue, AppColors.tintBlue, AppColors.signalBlue),
      Signal.green => (AppColors.signalGreen, AppColors.tintGreen, AppColors.signalGreen),
      Signal.greenSolid => (Colors.white, AppColors.signalGreen, AppColors.signalGreen),
      Signal.redSolid => (Colors.white, AppColors.signalRed, AppColors.signalRed),
      Signal.red => (AppColors.signalRed, AppColors.tintRed, AppColors.signalRed),
      Signal.neutral => (AppColors.ink600, AppColors.sheet100, AppColors.ruleFirm),
    };

/// The web's status plate: condensed upper-case text, 1px border, square.
class StatusPlate extends StatelessWidget {
  const StatusPlate(this.status, {super.key, this.text});
  final String? status;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final (ink, fill, border) = signalColors(signalOf(status));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: fill, border: Border.all(color: border)),
      child: Text(
        (text ?? label(status)).toUpperCase(),
        style: TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.65, color: ink, height: 1.2),
      ),
    );
  }
}

/// The plate-number tag of the web ("KLM456" in a black frame).
class PlateTag extends StatelessWidget {
  const PlateTag(this.plate, {super.key, this.large = false});
  final String plate;
  final bool large;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: large ? 10 : 6, vertical: large ? 4 : 1),
        decoration: BoxDecoration(color: AppColors.sheet000, border: Border.all(color: AppColors.ink900, width: large ? 2 : 1.5)),
        child: Text(
          plate.toUpperCase(),
          style: TextStyle(fontFamily: condensed, fontSize: large ? 24 : 16, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: AppColors.ink900),
        ),
      );
}
