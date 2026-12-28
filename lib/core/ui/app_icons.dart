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
  static const tasks = LucideIcons300.listTodo;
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
  static const add = LucideIcons300.plus;
  static const addPerson = LucideIcons300.userPlus;
  static const edit = LucideIcons300.pencil;
  static const options = LucideIcons300.slidersHorizontal;
  static const delete = LucideIcons300.trash2;
  static const copy = LucideIcons300.copy;
  static const close = LucideIcons300.x;
  static const check = LucideIcons300.check;
  static const search = LucideIcons300.search;
  static const previous = LucideIcons300.chevronLeft;
  static const next = LucideIcons300.chevronRight;
  static const expand = LucideIcons300.chevronsUpDown;
  static const forward = LucideIcons300.arrowRight;
  static const more = LucideIcons300.ellipsis;
  static const date = LucideIcons300.calendar;
  static const send = LucideIcons300.send;
  static const view = LucideIcons300.eye;
  static const hide = LucideIcons300.eyeOff;
  static const download = LucideIcons300.download;
  static const upload = LucideIcons300.upload;
  static const hold = LucideIcons300.pause;
  static const undo = LucideIcons300.undo2;
  static const external = LucideIcons300.externalLink;
  static const link = LucideIcons300.link;
  static const sync = LucideIcons300.refreshCw;
  static const estimate = LucideIcons300.wandSparkles;
  static const call = LucideIcons300.phone;
  static const start = LucideIcons300.play;
  static const note = LucideIcons300.notebookPen;
  static const photo = LucideIcons300.camera;

  // Notions.
  static const mail = LucideIcons300.mail;
  static const invoice = LucideIcons300.receiptText;
  static const quote = LucideIcons300.fileText;
  static const document = LucideIcons300.fileText;
  static const inspection = LucideIcons300.clipboardCheck;
  static const wordFile = LucideIcons300.filePen;
  static const pdf = LucideIcons300.fileDown;
  static const purchase = LucideIcons300.handshake;
  static const simulation = LucideIcons300.calculator;
  static const lot = LucideIcons300.doorOpen;
  static const house = LucideIcons300.house;
  static const parking = LucideIcons300.squareParking;
  static const shop = LucideIcons300.store;
  static const person = LucideIcons300.user;
  static const visit = LucideIcons300.calendarCheck;
  static const star = LucideIcons300.star;
  static const testMode = LucideIcons300.flaskConical;
  static const insurance = LucideIcons300.shield;
  static const agency = LucideIcons300.headset;
  static const repair = LucideIcons300.wrench;
  static const energy = LucideIcons300.zap;
  static const bankCard = LucideIcons300.creditCard;
  static const other = LucideIcons300.ellipsis;

  // États.
  static const todo = LucideIcons300.circle;
  static const done = LucideIcons300.circleCheck;
  static const warning = LucideIcons300.triangleAlert;
  static const blocked = LucideIcons300.circleX;
  static const notFound = LucideIcons300.searchX;
  static const cloud = LucideIcons300.cloud;
  static const cloudOff = LucideIcons300.cloudOff;
  static const cloudDone = LucideIcons300.cloudCheck;

  static const IconData chevron = next;
}
