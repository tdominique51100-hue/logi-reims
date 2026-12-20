// Alarmes Android : notifications programmées à l'heure exacte (même appli
// fermée ou téléphone verrouillé), sonnerie d'alarme répétée jusqu'à
// l'acquittement par le bouton « ACQUITTER ».

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../logique/departs.dart';

/// Appelée par Android quand on appuie sur « ACQUITTER » appli fermée :
/// la notification est déjà retirée par Android, il n'y a rien d'autre à faire.
@pragma('vm:entry-point')
void reponseNotificationArrierePlan(NotificationResponse reponse) {}

const _canal = 'alarmes_logi_reims';
const _flagInsistant = 4; // Notification.FLAG_INSISTENT : le son se répète

class AlarmeActive {
  AlarmeActive(this.id, this.titre, this.texte);
  final int id;
  final String titre;
  final String texte;
}

class ServiceAlarmes {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _pret = false;
  bool heureExacte = true;

  /// Les alarmes n'existent que sur Android (pas dans l'aperçu web).
  bool get disponible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> initialiser({void Function()? auToucher}) async {
    if (!disponible || _pret) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Paris'));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_alarme'),
      ),
      onDidReceiveNotificationResponse: (_) => auToucher?.call(),
      onDidReceiveBackgroundNotificationResponse:
          reponseNotificationArrierePlan,
    );
    await _android?.requestNotificationsPermission();
    heureExacte = await _android?.canScheduleExactNotifications() ?? true;
    _pret = true;
  }

  NotificationDetails _details(Alerte alerte) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _canal,
        'Alarmes Logi Reims',
        channelDescription:
            'Départs dans 5 minutes, convergences et itinéraires voie V',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        sound: const UriAndroidNotificationSound(
          'content://settings/system/alarm_alert',
        ),
        vibrationPattern: Int64List.fromList([0, 900, 500, 900, 500, 900]),
        additionalFlags: Int32List.fromList([_flagInsistant]),
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        color: switch (alerte.type) {
          // Mêmes couleurs que les alarmes plein écran (charte 1.4.0).
          TypeAlerte.convergence => const Color(0xFF9A4D00),
          TypeAlerte.voieV => const Color(0xFF2952A3),
          TypeAlerte.depart => const Color(0xFFB0122C),
        },
        styleInformation: BigTextStyleInformation(alerte.texte),
        actions: const [
          AndroidNotificationAction(
            'acquitter',
            'ACQUITTER',
            cancelNotification: true,
          ),
        ],
      ),
    );
  }

  /// Programme les alarmes à venir (les anciennes programmations sont annulées).
  Future<void> programmer(List<Alerte> alertes) async {
    if (!_pret) return;
    await _android?.cancelAllPendingNotifications();
    // Android limite le nombre d'alarmes : les 200 prochaines suffisent largement.
    for (final a in alertes.take(200)) {
      await _plugin.zonedSchedule(
        id: a.id,
        scheduledDate: tz.TZDateTime.from(a.debut, tz.local),
        notificationDetails: _details(a),
        androidScheduleMode: heureExacte
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        title: a.titre,
        body: a.texte,
      );
    }
  }

  /// Numéros des alarmes encore programmées (pas encore sonnées).
  Future<Set<int>> programmees() async {
    if (!_pret) return {};
    final liste = await _plugin.pendingNotificationRequests();
    return {for (final p in liste) p.id};
  }

  Future<void> afficher(Alerte a) async {
    if (!_pret) return;
    await _plugin.show(
      id: a.id,
      title: a.titre,
      body: a.texte,
      notificationDetails: _details(a),
    );
  }

  /// Alarmes en train de sonner (affichées et pas encore acquittées).
  Future<List<AlarmeActive>> actives() async {
    if (!_pret) return const [];
    final liste = await _plugin.getActiveNotifications();
    return [
      for (final n in liste)
        if (n.channelId == _canal && n.id != null)
          AlarmeActive(n.id!, n.title ?? '', n.body ?? ''),
    ];
  }

  Future<void> acquitter(Iterable<int> ids) async {
    if (!_pret) return;
    for (final id in ids) {
      await _plugin.cancel(id: id);
    }
  }

  Future<void> toutAnnuler() async {
    if (!_pret) return;
    await _plugin.cancelAll();
  }
}
