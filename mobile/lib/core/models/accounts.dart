// Customers, cash shifts and expenses, as the server sends them.

double _money(Object? v) => double.parse((v ?? 0).toString());
DateTime _date(Object? v) => DateTime.parse(v as String);

class Customer {
  final String id;
  final String name;
  final String? phone;
  final String? email;
  final String? note;
  final double balance; // what they owe
  final int saleCount;
  final Map<String, dynamic>? group;
  final int points;
  final bool receiptConsent;
  final double? creditLimit;
  final int? creditDays;
  final double overdue;
  final DateTime? dueDate; // of the oldest unpaid sale

  Customer({required this.id, required this.name, this.phone, this.email, this.note, this.balance = 0, this.saleCount = 0, this.group, this.points = 0, this.receiptConsent = false, this.creditLimit, this.creditDays, this.overdue = 0, this.dueDate});

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: j['id'],
        name: j['name'],
        phone: j['phone'],
        email: j['email'],
        note: j['note'],
        balance: _money(j['balance']),
        saleCount: j['saleCount'] ?? 0,
        group: j['group'] == null ? null : Map<String, dynamic>.from(j['group']),
        points: j['points'] ?? 0,
        receiptConsent: j['receiptConsent'] ?? false,
        creditLimit: j['creditLimit'] == null ? null : _money(j['creditLimit']),
        creditDays: j['creditDays'],
        overdue: _money(j['overdue']),
        dueDate: j['dueDate'] == null ? null : _date(j['dueDate']),
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'phone': phone, 'email': email, 'note': note, 'balance': balance, 'saleCount': saleCount, 'group': group, 'points': points, 'receiptConsent': receiptConsent, 'creditLimit': creditLimit, 'creditDays': creditDays, 'overdue': overdue, 'dueDate': dueDate?.toIso8601String()};
}

/// One line of a customer's statement.
class StatementEntry {
  final String type; // SALE, RETURN or PAYMENT
  final DateTime date;
  final String? orderId;
  final double amount;
  final double change; // to what they owe
  final double balance; // owed after this entry

  StatementEntry({required this.type, required this.date, this.orderId, required this.amount, required this.change, required this.balance});

  factory StatementEntry.fromJson(Map<String, dynamic> j) => StatementEntry(
        type: j['type'],
        date: _date(j['date']),
        orderId: j['orderId'],
        amount: _money(j['amount']),
        change: _money(j['change']),
        balance: _money(j['balance']),
      );
}

class Shift {
  final DateTime openedAt;
  final double openingCash;
  final double cashSales;
  final double creditPayments;
  final double cashIn;
  final double cashOut;
  final double cashRefunds;
  final double expenses;
  final double expectedCash;
  final List<({String type, double amount, String reason})> movements;
  /// What the card machine, bank and other payments should show.
  final Map<String, double> tenders;
  /// Cash taken as deposits on special orders.
  final double deposits;

  Shift({
    required this.openedAt,
    required this.openingCash,
    required this.expectedCash,
    this.cashSales = 0,
    this.creditPayments = 0,
    this.cashIn = 0,
    this.cashOut = 0,
    this.cashRefunds = 0,
    this.expenses = 0,
    this.movements = const [],
    this.tenders = const {},
    this.deposits = 0,
  });

  factory Shift.fromJson(Map<String, dynamic> j) => Shift(
        openedAt: _date(j['openedAt']),
        openingCash: _money(j['openingCash']),
        expectedCash: _money(j['expectedCash']),
        tenders: {for (final e in (j['tenders'] as Map? ?? {}).entries) e.key as String: _money(e.value['expected'])},
        cashSales: _money(j['cashSales']),
        deposits: _money(j['deposits']),
        creditPayments: _money(j['creditPayments']),
        cashIn: _money(j['cashIn']),
        cashOut: _money(j['cashOut']),
        cashRefunds: _money(j['cashRefunds']),
        expenses: _money(j['expenses']),
        movements: [for (final m in (j['movements'] as List?) ?? []) (type: m['type'] as String, amount: _money(m['amount']), reason: m['reason'] as String)],
      );
}

class PastShift {
  final String userName;
  final DateTime openedAt;
  final DateTime? closedAt;
  final double? expectedCash;
  final double? countedCash;
  final String id;
  final String? reviewedBy;
  final String? reviewOutcome;
  final String? reviewNote;
  final String? varianceReason;
  final Map<String, ({double expected, double? counted})> tenders;

  PastShift({required this.userName, required this.openedAt, this.closedAt, this.expectedCash, this.countedCash, this.id = '', this.reviewedBy, this.reviewOutcome, this.reviewNote, this.varianceReason, this.tenders = const {}});

  factory PastShift.fromJson(Map<String, dynamic> j) => PastShift(
        userName: j['userName'] ?? '',
        id: j['id'] ?? '',
        reviewedBy: j['reviewedBy'],
        reviewOutcome: j['reviewOutcome'],
        reviewNote: j['reviewNote'],
        varianceReason: j['varianceReason'],
        tenders: {for (final e in (j['tenders'] as Map? ?? {}).entries) e.key as String: (expected: _money(e.value['expected']), counted: e.value['counted'] == null ? null : _money(e.value['counted']))},
        openedAt: _date(j['openedAt']),
        closedAt: j['closedAt'] == null ? null : _date(j['closedAt']),
        expectedCash: j['expectedCash'] == null ? null : _money(j['expectedCash']),
        countedCash: j['countedCash'] == null ? null : _money(j['countedCash']),
      );
}

class Expense {
  final String id;
  final double amount;
  final String category;
  final String? payee;
  final String? note;
  final String paymentMethod;
  final DateTime date;
  final bool hasAttachment;

  Expense({required this.id, required this.amount, required this.category, this.payee, this.note, required this.paymentMethod, required this.date, this.hasAttachment = false});

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
        id: j['id'],
        amount: _money(j['amount']),
        category: j['category'],
        payee: j['payee'],
        note: j['note'],
        paymentMethod: j['paymentMethod'],
        date: _date(j['date']),
        hasAttachment: j['hasAttachment'] ?? false,
      );
}
