import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';

/// Icônes de l'application : une seule famille (Lucide, traits fins).
///
/// Les écrans utilisent ces noms, jamais `Icons.` ni Lucide directement : on
/// garde ainsi une icône par notion.
abstract final class AppIcons {
  // Navigation.
  static const home = LucideIcons300.house;
  static const prospection = LucideIcons300.telescope;
  static const works = LucideIcons300.hammer;
  static const building = LucideIcons300.building2;
  static const letting = LucideIcons300.keyRound;
  static const charges = LucideIcons300.receipt;
  static const company = LucideIcons300.briefcase;
  static const loan = LucideIcons300.landmark;
  static const contacts = LucideIcons300.usersRound;
  static const settings = LucideIcons300.settings;
  static const menu = LucideIcons300.menu;

  // Actions.
  static const previous = LucideIcons300.chevronLeft;
  static const next = LucideIcons300.chevronRight;
  static const expand = LucideIcons300.chevronsUpDown;
  static const more = LucideIcons300.ellipsis;
  static const date = LucideIcons300.calendar;
  static const edit = LucideIcons300.slidersHorizontal;
  static const send = LucideIcons300.send;
  static const view = LucideIcons300.eye;
  static const download = LucideIcons300.download;
  static const undo = LucideIcons300.undo2;

  // Repères.
  static const mail = LucideIcons300.mail;
  static const invoice = LucideIcons300.receiptText;
  static const purchase = LucideIcons300.handshake;
  static const todo = LucideIcons300.circle;
  static const done = LucideIcons300.circleCheck;

  static const IconData chevron = next;
}
