import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:m18_residences_admin/features/billing/bloc/bill_scope.dart';
import 'package:m18_residences_shared/m18_residences_shared.dart';

import 'billing_event.dart';
import 'billing_state.dart';

class BillingBloc extends Bloc<BillingEvent, BillingState> {
  final ReadingApi readingApi;
  final RoomApi roomApi;
  final TenantApi tenantApi;
  final BillApi billApi;
  final BillingSettingsApi settingsApi;

  BillingBloc({required this.readingApi, required this.roomApi, required this.tenantApi, required this.billApi, required this.settingsApi})
    : super(BillingInitial()) {
    on<LoadBills>(_onLoadBills);
    on<EnsureBills>(_onEnsureBills);
    on<AddBill>(_onAddBill);
    on<UpdateBill>(_onUpdateBill);
    on<DeleteBill>(_onDeleteBill);
    on<SetDefaultRate>(_onSetDefaultRate);
  }

  /// The last loaded data (action results replace the state for a moment).
  BillingLoaded? _loaded;

  void _emitLoaded(Emitter<BillingState> emit, BillingLoaded state) => emit(_loaded = state);

  Future<void> _onLoadBills(LoadBills event, Emitter<BillingState> emit) async {
    emit(BillingLoading());
    try {
      final since = BillCoverage.sinceFor(DateTime.now());
      // Independent requests, sent together; the first failure is reported.
      final data = await Future.wait<Object>([
        billApi.list(since: since),
        billApi.years(),
        roomApi.list(),
        tenantApi.list(),
        readingApi.list(),
        settingsApi.get(),
      ]);
      _emitLoaded(
        emit,
        BillingLoaded(
          data[0] as List<Bill>,
          data[2] as List<Room>,
          data[3] as List<Tenant>,
          data[4] as List<Reading>,
          years: data[1] as List<int>,
          coverage: BillCoverage(since: since),
          defaultRate: (data[5] as BillingSettings).electricityRate,
        ),
      );
    } catch (e) {
      emit(BillingError(describeError('Failed to load billing data', e)));
    }
  }

  Future<void> _onEnsureBills(EnsureBills event, Emitter<BillingState> emit) async {
    final loaded = _loaded;
    if (loaded == null || loaded.loadingMore || loaded.coverage.covers(event.view)) return;
    _emitLoaded(emit, loaded.copyWith(loadingMore: true));
    final query = BillQuery.of(event.view);
    try {
      final more = await billApi.list(year: query.year, tenantId: query.tenantId, roomId: query.roomId);
      // A reload may have replaced the data meanwhile; merge into the newest.
      final current = _loaded ?? loaded;
      final byId = {for (final bill in current.bills) bill.id: bill, for (final bill in more) bill.id: bill};
      final bills = byId.values.toList()
        ..sort((a, b) {
          final byDate = b.createdAt.compareTo(a.createdAt);
          return byDate != 0 ? byDate : b.id.compareTo(a.id);
        });
      _emitLoaded(emit, current.copyWith(bills: bills, coverage: current.coverage.including(event.view), loadingMore: false));
    } catch (e) {
      _emitLoaded(emit, (_loaded ?? loaded).copyWith(loadingMore: false));
      emit(BillingActionFailed(describeError('Failed to load more bills', e)));
    }
  }

  Future<void> _onAddBill(AddBill event, Emitter<BillingState> emit) async {
    final Bill created;
    try {
      created = await billApi.create(event.request);
    } catch (e) {
      emit(BillingActionFailed(describeError('Failed to create bill', e)));
      return;
    }
    final receipt = event.receipt;
    if (receipt != null) {
      try {
        await billApi.uploadReceipt(created.id, event.request, bytes: receipt.bytes, filename: receipt.filename, contentType: receipt.contentType);
      } catch (e) {
        add(LoadBills());
        emit(BillingActionFailed(describeError('Bill created, but the receipt upload failed', e)));
        return;
      }
    }
    if (!await _uploadPayment(created.id, event.payment, emit, 'Bill created')) return;
    add(LoadBills());
    emit(AddSuccess());
  }

  /// Uploads [payment] (if any) to bill [id] after the bill itself was saved; on failure reloads, reports
  /// "[saved], but the payment upload failed" and returns false.
  Future<bool> _uploadPayment(int id, PreparedReceipt? payment, Emitter<BillingState> emit, String saved) async {
    if (payment == null) return true;
    try {
      await billApi.uploadPayment(id, bytes: payment.bytes, filename: payment.filename, contentType: payment.contentType);
      return true;
    } catch (e) {
      add(LoadBills());
      emit(BillingActionFailed(describeError('$saved, but the payment upload failed', e)));
      return false;
    }
  }

  Future<void> _onUpdateBill(UpdateBill event, Emitter<BillingState> emit) async {
    try {
      final receipt = event.receipt;
      if (receipt == null) {
        await billApi.update(event.id, event.request);
      } else {
        await billApi.uploadReceipt(event.id, event.request, bytes: receipt.bytes, filename: receipt.filename, contentType: receipt.contentType);
      }
    } catch (e) {
      emit(BillingActionFailed(describeError('Failed to update bill', e)));
      return;
    }
    if (!await _uploadPayment(event.id, event.payment, emit, 'Bill updated')) return;
    if (event.removePayment) {
      try {
        await billApi.clearPayment(event.id);
      } catch (e) {
        add(LoadBills());
        emit(BillingActionFailed(describeError('Bill updated, but removing the payment failed', e)));
        return;
      }
    }
    add(LoadBills());
    emit(UpdateSuccess());
  }

  Future<void> _onSetDefaultRate(SetDefaultRate event, Emitter<BillingState> emit) async {
    try {
      final saved = await settingsApi.update(BillingSettings(electricityRate: event.rate));
      final loaded = _loaded;
      emit(DefaultRateSaved());
      if (loaded != null) _emitLoaded(emit, loaded.copyWith(defaultRate: saved.electricityRate));
    } catch (e) {
      emit(BillingActionFailed(describeError('Failed to save the default rate', e)));
    }
  }

  Future<void> _onDeleteBill(DeleteBill event, Emitter<BillingState> emit) async {
    try {
      await billApi.delete(event.id);
      event.onComplete.complete();
      add(LoadBills());
      emit(DeleteSuccess());
    } catch (e) {
      event.onComplete.completeError(e);
      emit(BillingActionFailed(describeError('Failed to delete bill', e)));
    }
  }
}
