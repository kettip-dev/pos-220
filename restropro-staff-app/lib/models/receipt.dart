class ReceiptLine {
  ReceiptLine(
      {required this.qty,
      required this.title,
      this.detail,
      required this.amount});
  final int qty;
  final String title;
  final String? detail;
  final double amount;
}

class ReceiptPayment {
  ReceiptPayment(this.title, this.amount);
  final String title;
  final double amount;
}

class ReceiptData {
  ReceiptData({
    required this.storeName,
    this.storeAddress,
    this.storePhone,
    this.tokenNo,
    this.invoiceNo,
    this.tableTitle,
    required this.diningLabel,
    required this.cashier,
    required this.date,
    required this.lines,
    required this.subtotal,
    required this.tax,
    required this.serviceCharge,
    required this.discount,
    required this.total,
    required this.payments,
    required this.changeDue,
    this.changeDueKhr,
  });
  final String storeName;
  final String? storeAddress;
  final String? storePhone;
  final String? tokenNo;
  final String? invoiceNo;
  final String? tableTitle;
  final String diningLabel;
  final String cashier;
  final DateTime date;
  final List<ReceiptLine> lines;
  final double subtotal;
  final double tax;
  final double serviceCharge;
  final double discount;
  final double total;
  final List<ReceiptPayment> payments;

  /// Change handed back in the store currency, and in riel on top of that.
  final double changeDue;
  final double? changeDueKhr;
}
