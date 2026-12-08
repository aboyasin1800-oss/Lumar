import 'package:flutter/foundation.dart';

import '../models/finance_models.dart';
import '../repositories/finance_repository.dart';

enum GeneralCashAccountStatus {
  notLoaded,
  loading,
  ready,
  unavailable,
  failed,
}

class GeneralCashAccountState extends ChangeNotifier {
  GeneralCashAccountState({FinanceRepository? repository})
      : _repository = repository ?? FinanceRepository();

  static final GeneralCashAccountState instance =
      GeneralCashAccountState();

  final FinanceRepository _repository;
  CashAccount? _account;
  GeneralCashAccountStatus _status = GeneralCashAccountStatus.notLoaded;
  Future<CashAccount?>? _inFlight;
  bool _failureRefreshStarted = false;
  int _generation = 0;

  CashAccount? get account => _account;
  int? get accountId => _account?.id;
  GeneralCashAccountStatus get status => _status;
  bool get isReady => _status == GeneralCashAccountStatus.ready && _account != null;

  Future<CashAccount?> ensureLoaded({bool force = false}) {
    if (!force && isReady) {
      return Future<CashAccount?>.value(_account);
    }
    if (_inFlight != null) {
      return _inFlight!;
    }

    _status = GeneralCashAccountStatus.loading;
    notifyListeners();

    final generation = _generation;
    late final Future<CashAccount?> future;
    future = _repository
        .resolveGeneralCashAccount(requireReceiptEnabled: true)
        .then((account) {
          if (generation != _generation) return account;
          _failureRefreshStarted = false;
          _account = account;
          _status = account == null
              ? GeneralCashAccountStatus.unavailable
              : GeneralCashAccountStatus.ready;
          notifyListeners();
          return account;
        })
        .catchError((Object _) {
          if (generation == _generation) {
            _account = null;
            _status = GeneralCashAccountStatus.failed;
          }
          notifyListeners();
          return null;
        })
        .whenComplete(() {
          if (identical(_inFlight, future)) {
            _inFlight = null;
          }
        });

    _inFlight = future;
    return future;
  }

  void updateFromSavedSetting(CashAccount? account) {
    _generation++;
    _failureRefreshStarted = false;
    _account = account;
    _status = account == null
        ? GeneralCashAccountStatus.unavailable
        : GeneralCashAccountStatus.ready;
    notifyListeners();
  }

  Future<CashAccount?> refreshOnceAfterFailure() {
    if (_failureRefreshStarted) {
      return _inFlight ?? Future<CashAccount?>.value(_account);
    }
    _failureRefreshStarted = true;
    return ensureLoaded(force: true);
  }

}
