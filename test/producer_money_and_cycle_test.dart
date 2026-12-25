import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/data/crop_cycle.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_filter.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';

Expense _exp(String crop, int amount) => Expense.fromJson({
      'id': 'e-$crop-$amount',
      'crop': crop,
      'amountFcfa': amount,
      'expenseDate': '2026-12-01',
      'category': 'intrants',
      'label': 'Charge',
      'enteredByProducer': true,
    });

Sale _sale(String crop, int total, {String status = 'validée'}) =>
    Sale.fromJson({
      'id': 's-$crop-$total',
      'crop': crop,
      'quantityKg': 10,
      'pricePerKgFcfa': total ~/ 10,
      'totalFcfa': total,
      'paidFcfa': status == 'validée' ? total : 0,
      'saleDate': '2026-12-02',
      'validationStatus': status,
      'enteredByProducer': true,
    });

void main() {
  test('filtre par culture : charges et total', () {
    final expenses = [_exp('Oignon', 10000), _exp('Tomate', 4000)];
    expect(expensesTotalOf(expensesForCrop(expenses, null)), 14000);
    expect(expensesTotalOf(expensesForCrop(expenses, '')), 14000);
    expect(expensesTotalOf(expensesForCrop(expenses, 'Oignon')), 10000);
    expect(expensesForCrop(expenses, 'oignon'), hasLength(1));
  });

  test('filtre par culture : recettes, marge, Total', () {
    final sales = [
      _sale('Oignon', 20000),
      _sale('Tomate', 8000, status: 'à valider'),
      _sale('Oignon', 3000, status: 'refusée'),
    ];
    expect(salesRevenueOf(salesForCrop(sales, null)), 28000);
    expect(salesRevenueOf(salesForCrop(sales, 'Tomate')), 8000);
    expect(salesPaidOf(salesForCrop(sales, 'Oignon')), 20000);
    final expenses = [_exp('Oignon', 5000)];
    expect(
        operatingMarginOf(
            expensesForCrop(expenses, 'Oignon'), salesForCrop(sales, 'Oignon')),
        15000);
  });

  test('date de récolte proposée selon semis et durée', () {
    expect(harvestMonthsForCrop('Oignon'), 4);
    expect(harvestMonthsForCrop('Tomate'), 3);
    expect(estimateHarvestDate(DateTime(2026, 11, 18), 'Oignon'),
        DateTime(2027, 3, 18));
    expect(estimateHarvestDate(DateTime(2026, 1, 31), 'Laitue'),
        DateTime(2026, 3, 31));
    expect(estimateHarvestDate(DateTime(2026, 12, 31), 'Laitue'),
        DateTime(2027, 2, 28));
    expect(harvestMonthsForCrop('Fraise'), isNull);
    expect(estimateHarvestDate(DateTime(2026, 12, 1), 'Fraise'), isNull);
  });

  test('campagne : statut et type personnel lus depuis l API', () {
    final c = Campaign.fromJson({
      'id': 'c1',
      'name': 'Oignon 2027',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
      'status': 'active',
      'producerId': 'p1',
    });
    expect(c.running, isTrue);
    expect(c.personal, isTrue);
  });

  test('refus d un nom de campagne déjà pris', () {
    final space = ProducerSpace();
    space.campaigns.add(Campaign.fromJson({
      'id': 'c1',
      'name': 'Oignon 2027',
      'kind': 'personnelle',
      'status': 'en cours',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
    }));
    expect(space.campaignNameTaken('oignon 2027'), isTrue);
    expect(space.campaignNameTaken('Tomate 2027'), isFalse);
    expect(space.campaignNameTaken('Oignon 2027', exceptId: 'c1'), isFalse);
  });
}
