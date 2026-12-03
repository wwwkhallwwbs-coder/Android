import 'package:flutter/material.dart';

import '../../core/accounting.dart';
import '../../core/labels_ar.dart';
import '../../core/numbers.dart';
import '../../data/models.dart';
import '../../data/remittance_repository.dart';
import '../common/day_widgets.dart';
import '../history/history_controller.dart';
import '../history/history_screen.dart';
import '../production/production_controller.dart' show lockedDayMessage;
import 'accounts_controller.dart';
import 'receipt_photos.dart';

/// قسم «الحساب»، حسب التصميم المعتمد:
/// - حساب البنكجي (إيراد الشباك − المصروفات العامة) وتوريدته وتنبيه فرقها.
/// - حساب الوكيل (حساب البنكجي + حساب التوزيع + المرحَّل من أمس − مصروفاته
///   الشخصية) وتوريدته لصاحب المخبز، وما يُرحَّل منه إلى الغد.
/// - «حفظ حساب اليوم»: يحفظ لقطة الحساب ويقفل اليوم بكل أقسامه بعد تأكيد.
/// - «الأيام السابقة» (تبويب ثالث إن وُجد [history]): الأيام المقفلة وحساب الشهر
///   وطلب تعديل يوم مقفل (الشاشة 12 في التصميم).
///
/// تملك [controller] و[history] وتتخلص منهما عند إغلاقها.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({
    super.key,
    required this.controller,
    required this.receipts,
    required this.onOpenSettings,
    this.history,
  });

  final AccountsController controller;

  /// الأيام السابقة وحساب الشهر؛ بدونه لا يظهر التبويب الثالث.
  final HistoryController? history;

  /// صور إشعارات التحويل البنكي (التقاطها وعرضها).
  final ReceiptPhotos receipts;

  /// يفتح شاشة الإعدادات (عند عدم اكتمال الأسعار).
  final Future<void> Function() onOpenSettings;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  /// 0 = حساب البنكجي، 1 = حساب الوكيل، 2 = الأيام السابقة.
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.ensureLoaded();
  }

  @override
  void dispose() {
    widget.controller.dispose();
    widget.history?.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    await widget.onOpenSettings();
    if (mounted) {
      await widget.controller.openDay();
    }
  }

  /// مبدّل تبويبات القسم. يظهر أول كل تبويب، حتى في «الأيام السابقة».
  Widget _tabs() {
    final history = widget.history;
    return SegmentedButton<int>(
      key: const ValueKey<String>('accounts-tab'),
      showSelectedIcon: false,
      segments: [
        const ButtonSegment<int>(value: 0, label: Text('حساب البنكجي')),
        const ButtonSegment<int>(value: 1, label: Text('حساب الوكيل')),
        if (history != null) const ButtonSegment<int>(value: 2, label: Text('الأيام السابقة')),
      ],
      selected: {_tab},
      onSelectionChanged: (values) {
        setState(() => _tab = values.first);
        if (values.first == 2) {
          history?.ensureLoaded();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final history = widget.history;
    if (_tab == 2 && history != null) {
      return ListenableBuilder(
        listenable: history,
        builder: (context, _) {
          return Scaffold(
            backgroundColor: pageBackground,
            appBar: buildHistoryAppBar(history, accent: SectionAccent.of(context)),
            body: SafeArea(child: HistoryPanel(controller: history, header: _tabs())),
          );
        },
      );
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: pageBackground,
          appBar: buildDayAppBar(
            title: 'الحساب',
            date: controller.date,
            isToday: controller.isToday,
            canMove: !controller.loading,
            canGoPrevious: controller.canGoPrevious,
            canGoNext: controller.canGoNext,
            onPrevious: () => controller.goToPrevious(),
            onNext: () => controller.goToNext(),
            accent: SectionAccent.of(context),
          ),
          body: SafeArea(child: _body(controller)),
        );
      },
    );
  }

  Widget _body(AccountsController controller) {
    if (controller.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.loadFailed) {
      return DayLoadFailed(
        message: controller.error ?? 'تعذر تحميل اليوم',
        onRetry: () => controller.load(),
      );
    }
    final day = controller.day;
    final bankaji = controller.bankaji;
    final window = controller.window;
    final expenses = controller.expenseTotals;
    final account = controller.dayAccount;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (controller.error != null)
          DayErrorBanner(
            message: controller.error!,
            onClose: controller.dismissError,
          ),
        if (day == null ||
            bankaji == null ||
            window == null ||
            expenses == null ||
            account == null)
          DayNotOpened(
            needsSettings: controller.needsSettings,
            onOpenDay: () => controller.openDay(),
            onOpenSettings: () => _openSettings(),
          )
        else ...[
          _tabs(),
          const SizedBox(height: 12),
          if (day.isLocked) ...[
            const DayWarningBanner(
              message: lockedDayMessage,
              icon: Icons.lock_outline,
            ),
            const SizedBox(height: 12),
          ],
          if (_tab == 0) ...[
            _BankajiCard(
              day: day,
              window: window,
              bankaji: bankaji,
            ),
            const SizedBox(height: 12),
            _RemittanceCard(
              // تُعاد تهيئة النموذج عند تغيّر اليوم أو المحفوظ، لا عند كل تحديث.
              key: ValueKey<String>(
                'remit-bankaji-${controller.date}-${controller.remittance?.amount}-'
                '${controller.remittance?.method.name}-'
                '${controller.remittance?.referenceNo}-'
                '${controller.remittance?.receiptImagePath}',
              ),
              controller: controller,
              receipts: widget.receipts,
              role: RemittanceRole.bankaji,
              bankaji: bankaji,
              account: account,
              locked: day.isLocked,
            ),
          ] else ...[
            _AgentCard(day: day, window: window, account: account),
            const SizedBox(height: 12),
            _RemittanceCard(
              key: ValueKey<String>(
                'remit-agent-${controller.date}-${controller.agentRemittance?.amount}-'
                '${controller.agentRemittance?.method.name}-'
                '${controller.agentRemittance?.referenceNo}-'
                '${controller.agentRemittance?.receiptImagePath}',
              ),
              controller: controller,
              receipts: widget.receipts,
              role: RemittanceRole.agent,
              bankaji: bankaji,
              account: account,
              locked: day.isLocked,
            ),
          ],
          const SizedBox(height: 12),
          _CloseCard(controller: controller),
        ],
        const NextSectionButton(),
      ],
    );
  }
}

/// سطر في بطاقة الحساب: الاسم (وتحته شرح صغير)، فإشارة، فالرقم.
class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.valueKey,
    required this.value,
    this.caption,
    this.sign = '',
  });

  final String label;
  final String? caption;
  final String sign;
  final Key valueKey;
  final String value;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 15, color: textPrimary)),
                if (caption != null)
                  Text(
                    caption!,
                    style: const TextStyle(fontSize: 12, color: textSecondary),
                  ),
              ],
            ),
          ),
          if (sign.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Text(
                sign,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: accent.main,
                ),
              ),
            ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              key: valueKey,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «المطلوب» بخط كبير داخل مربع بلون القسم (أحمر إن نزل عن الصفر).
class _BigAmount extends StatelessWidget {
  const _BigAmount({
    required this.label,
    required this.valueKey,
    required this.value,
    required this.negative,
  });

  final String label;
  final Key valueKey;
  final String value;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    final color = negative ? dangerColor : accent.main;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      decoration: BoxDecoration(
        color: negative ? dangerSoft : accent.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color),
            ),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              key: valueKey,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة «حساب البنكجي»: إيراد الشباك − المصروفات العامة = حساب البنكجي.
class _BankajiCard extends StatelessWidget {
  const _BankajiCard({
    required this.day,
    required this.window,
    required this.bankaji,
  });

  final DayRecord day;
  final WindowAccount window;
  final BankajiAccount bankaji;

  @override
  Widget build(BuildContext context) {
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('حساب البنكجي'),
          const SizedBox(height: 4),
          _AmountRow(
            label: 'إيراد الشباك',
            caption:
                '${formatThousands(window.windowLoaves)} عيشة × ${formatThousands(day.windowPrice)}',
            valueKey: const ValueKey<String>('window-revenue'),
            value: formatThousands(bankaji.windowRevenue),
          ),
          _AmountRow(
            label: 'مصروفات البنكجي',
            sign: '−',
            valueKey: const ValueKey<String>('general-expenses'),
            value: formatThousands(bankaji.generalExpenses),
          ),
          const Divider(height: 20),
          _BigAmount(
            label: 'حساب البنكجي',
            valueKey: const ValueKey<String>('bankaji-required'),
            value: formatThousands(bankaji.required),
            negative: bankaji.required < 0,
          ),
          const SizedBox(height: 8),
          const Text(
            'المصروفات الشخصية للوكيل لا تدخل هنا.',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
        ],
      ),
    );
  }
}

/// بطاقة التوريدة (للبنكجي أو للوكيل): المبلغ المورَّد وطريقته، ثم حالتها.
/// البنكجي: تنبيه الفرق عن المطلوب. الوكيل: ما يُرحَّل منه إلى الغد.
class _RemittanceCard extends StatefulWidget {
  const _RemittanceCard({
    super.key,
    required this.controller,
    required this.receipts,
    required this.role,
    required this.bankaji,
    required this.account,
    required this.locked,
  });

  final AccountsController controller;
  final ReceiptPhotos receipts;
  final RemittanceRole role;
  final BankajiAccount bankaji;
  final DayAccount account;
  final bool locked;

  bool get isAgent => role == RemittanceRole.agent;

  @override
  State<_RemittanceCard> createState() => _RemittanceCardState();
}

class _RemittanceCardState extends State<_RemittanceCard> {
  late final TextEditingController _amount;
  late final TextEditingController _reference;
  late RemittanceMethod _method;

  /// مسار صورة إشعار التحويل المرفقة، أو null.
  String? _receipt;

  /// رسالة فحص محلي (مبلغ فارغ أو غير صالح).
  String? _problem;

  @override
  void initState() {
    super.initState();
    final saved = widget.isAgent
        ? widget.controller.agentRemittance
        : widget.controller.remittance;
    _amount = TextEditingController(text: saved == null ? '' : saved.amount.toString());
    _reference = TextEditingController(text: saved?.referenceNo ?? '');
    _method = saved?.method ?? RemittanceMethod.cash;
    _receipt = saved?.receiptImagePath;
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseWholeNumber(_amount.text);
    if (amount == null) {
      setState(() => _problem = 'اكتب المبلغ المورَّد بالأرقام');
      return;
    }
    setState(() => _problem = null);
    FocusScope.of(context).unfocus();
    await widget.controller.saveRemittance(
      widget.role,
      amount: amount,
      method: _method,
      referenceNo: _reference.text,
      receiptImagePath: _method == RemittanceMethod.bank ? _receipt : null,
    );
  }

  /// يلتقط صورة الإشعار أو يختارها، وأي فشل (كاميرا غير متاحة مثلاً) يظهر برسالة.
  Future<void> _pickReceipt(ReceiptSource source) async {
    try {
      final path = await widget.receipts.pick(source);
      if (path != null && mounted) {
        setState(() {
          _receipt = path;
          _problem = null;
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _problem = 'تعذر إرفاق الصورة: $e');
      }
    }
  }

  /// يعرض الصورة كبيرة (تكبير بالأصابع).
  void _previewReceipt(String path) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InteractiveViewer(child: widget.receipts.image(path)),
            ),
            TextButton(
              key: const ValueKey<String>('receipt-close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  /// مصغّرة الصورة المرفقة، والضغط عليها يكبّرها.
  Widget _thumb(String path) {
    return InkWell(
      key: const ValueKey<String>('receipt-thumb'),
      onTap: () => _previewReceipt(path),
      borderRadius: BorderRadius.circular(10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: widget.receipts.image(path, size: 72),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final saved = widget.isAgent ? controller.agentRemittance : controller.remittance;
    final requiredAmount =
        widget.isAgent ? widget.account.agentRequired : widget.bankaji.required;
    final accent = SectionAccent.of(context);
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PanelTitle(widget.isAgent ? 'توريدتك لصاحب المخبز' : 'توريدة اليوم للبنكجي'),
          const SizedBox(height: 4),
          _AmountRow(
            label: widget.isAgent ? 'المطلوب توريده منك' : 'المطلوب توريده من البنكجي',
            valueKey: const ValueKey<String>('remit-required'),
            value: formatThousands(requiredAmount),
          ),
          const SizedBox(height: 4),
          if (widget.locked)
            _lockedView(saved)
          else
            _form(accent),
          const SizedBox(height: 12),
          if (widget.isAgent)
            _agentStatus(controller, saved)
          else
            _status(controller, widget.bankaji, saved),
        ],
      ),
    );
  }

  Widget _lockedView(RemittanceRow? saved) {
    if (saved == null) {
      return const Text(
        'لا توريدة مسجلة في هذا اليوم',
        style: TextStyle(color: textSecondary),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _AmountRow(
          label: 'المبلغ المورَّد',
          valueKey: const ValueKey<String>('remit-saved-amount'),
          value: formatThousands(saved.amount),
        ),
        Text(
          saved.method == RemittanceMethod.bank
              ? 'تحويل بنكي${(saved.referenceNo ?? '').isEmpty ? '' : ' · رقم العملية ${saved.referenceNo}'}'
              : 'نقداً',
          style: const TextStyle(fontSize: 13, color: textSecondary),
        ),
        if (saved.receiptImagePath != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              _thumb(saved.receiptImagePath!),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'صورة الإشعار مرفقة',
                  key: ValueKey<String>('receipt-attached'),
                  style: TextStyle(fontSize: 13, color: textSecondary),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _form(AccentColors accent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'المبلغ المورَّد',
          style: TextStyle(fontSize: 14, color: textPrimary),
        ),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey<String>('remit-amount'),
          controller: _amount,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          decoration: boxDecoration(hint: '0', verticalPadding: 13),
        ),
        const SizedBox(height: 12),
        SegmentedButton<RemittanceMethod>(
          key: const ValueKey<String>('remit-method'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment<RemittanceMethod>(
              value: RemittanceMethod.bank,
              label: Text('تحويل بنكي'),
            ),
            ButtonSegment<RemittanceMethod>(
              value: RemittanceMethod.cash,
              label: Text('نقداً'),
            ),
          ],
          selected: {_method},
          onSelectionChanged: (values) => setState(() {
            _method = values.first;
            _problem = null;
          }),
        ),
        if (_method == RemittanceMethod.bank) ...[
          const SizedBox(height: 12),
          const Text(
            'رقم العملية',
            style: TextStyle(fontSize: 14, color: textPrimary),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey<String>('remit-reference'),
            controller: _reference,
            maxLength: maxReferenceLength,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
            decoration: boxDecoration(hint: 'رقم عملية التحويل').copyWith(counterText: ''),
          ),
          const SizedBox(height: 12),
          const Text(
            'صورة الإشعار',
            style: TextStyle(fontSize: 14, color: textPrimary),
          ),
          const SizedBox(height: 6),
          if (_receipt != null) ...[
            Row(
              children: [
                _thumb(_receipt!),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'تم إرفاق الصورة',
                    key: ValueKey<String>('receipt-attached'),
                    style: TextStyle(fontSize: 13, color: textPrimary),
                  ),
                ),
                TextButton(
                  key: const ValueKey<String>('receipt-remove'),
                  onPressed: () => setState(() => _receipt = null),
                  style: TextButton.styleFrom(foregroundColor: dangerColor),
                  child: const Text('إزالة'),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('receipt-camera'),
                  onPressed: () => _pickReceipt(ReceiptSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(_receipt == null ? 'التقاط صورة' : 'صورة جديدة'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('receipt-gallery'),
                  onPressed: () => _pickReceipt(ReceiptSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('من المعرض'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'اكتب رقم العملية أو أرفق صورة الإشعار (يكفي أحدهما).',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
        ],
        if (_problem != null) ...[
          const SizedBox(height: 8),
          Text(_problem!, style: const TextStyle(color: dangerColor)),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: 48,
          child: FilledButton(
            key: const ValueKey<String>('remit-save'),
            style: FilledButton.styleFrom(
              backgroundColor: accent.main,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _save,
            child: const Text('حفظ التوريدة'),
          ),
        ),
      ],
    );
  }

  /// حالة توريدة الوكيل: ما بقي عليه يُرحَّل إلى حساب الغد، وما زاد يُخصم منه.
  Widget _agentStatus(AccountsController controller, RemittanceRow? saved) {
    if (saved == null) {
      return const DayWarningBanner(
        message: 'لم تُسجَّل توريدتك بعد. كل المطلوب سيُرحَّل إلى حساب الغد.',
        icon: Icons.info_outline,
      );
    }
    final carry = widget.account.agentCarryOut;
    if (carry > 0) {
      return DayWarningBanner(
        key: const ValueKey<String>('agent-carry-out'),
        message: 'المتبقي عليك ${formatThousands(carry)} ينتقل إلى حساب الغد.',
      );
    }
    if (carry < 0) {
      return DayWarningBanner(
        key: const ValueKey<String>('agent-carry-out'),
        message: 'ورَّدت زيادة ${formatThousands(-carry)}، وتُخصم من حساب الغد.',
      );
    }
    return Row(
      children: [
        const Icon(Icons.check_circle_outline, color: brandGreen),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            controller.justSaved
                ? 'تم حفظ توريدتك، وحسابك مصفّى: لا مرحَّل إلى الغد.'
                : 'توريدتك مطابقة للمطلوب: لا مرحَّل إلى الغد.',
            key: const ValueKey<String>('remit-ok'),
            style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  /// حالة التوريدة: لم تُسجَّل، أو مطابقة، أو تنبيه الفرق (يظهر فقط عند الاختلاف).
  Widget _status(
    AccountsController controller,
    BankajiAccount bankaji,
    RemittanceRow? saved,
  ) {
    if (saved == null) {
      return const DayWarningBanner(
        message: 'لم تُسجَّل توريدة اليوم بعد.',
        icon: Icons.info_outline,
      );
    }
    if (bankaji.hasDiff) {
      return DayWarningBanner(
        key: const ValueKey<String>('bankaji-diff'),
        message: '${bankajiDiffLabel(bankaji.diff)}\n'
            'المورَّد ${formatThousands(bankaji.remitted)} '
            'والمطلوب ${formatThousands(bankaji.required)}.',
      );
    }
    return Row(
      children: [
        const Icon(Icons.check_circle_outline, color: brandGreen),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            controller.justSaved
                ? 'تم حفظ التوريدة، وهي مطابقة للمطلوب.'
                : 'المورَّد مطابق للمطلوب.',
            key: const ValueKey<String>('remit-ok'),
            style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

/// بطاقة «حساب الوكيل»: حساب البنكجي + حساب التوزيع + المرحَّل من أمس −
/// مصروفاته الشخصية = المطلوب منه.
class _AgentCard extends StatelessWidget {
  const _AgentCard({
    required this.day,
    required this.window,
    required this.account,
  });

  final DayRecord day;
  final WindowAccount window;
  final DayAccount account;

  @override
  Widget build(BuildContext context) {
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('حساب الوكيل'),
          const SizedBox(height: 4),
          _AmountRow(
            label: 'حساب البنكجي',
            valueKey: const ValueKey<String>('agent-bankaji'),
            value: formatThousands(account.bankajiRequired),
          ),
          _AmountRow(
            label: 'حساب التوزيع',
            sign: '+',
            caption:
                '${formatThousands(window.distributedLoaves)} عيشة × ${formatThousands(day.distributionPrice)}',
            valueKey: const ValueKey<String>('agent-distribution'),
            value: formatThousands(account.distributionTotal),
          ),
          _AmountRow(
            label: 'المرحَّل من أمس',
            sign: account.agentCarryIn >= 0 ? '+' : '',
            caption: 'ما بقي عليك من الأيام السابقة',
            valueKey: const ValueKey<String>('agent-carry-in'),
            value: formatThousands(account.agentCarryIn),
          ),
          _AmountRow(
            label: 'مصروفاتك الشخصية',
            sign: '−',
            caption: 'تُنقص المطلوب منك اليوم',
            valueKey: const ValueKey<String>('agent-personal'),
            value: formatThousands(account.agentPersonalExpenses),
          ),
          const Divider(height: 20),
          _BigAmount(
            label: 'المطلوب منك',
            valueKey: const ValueKey<String>('agent-required'),
            value: formatThousands(account.agentRequired),
            negative: account.agentRequired < 0,
          ),
          const SizedBox(height: 8),
          const Text(
            'مصروفات البنكجي العامة خُصمت في حساب البنكجي، فلا تُخصم هنا مرة ثانية.',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.5),
          ),
          const SizedBox(height: 4),
          const Text(
            'مصروفاتك الشخصية تُجمع طوال الشهر وتُخصم من راتبك في آخره.',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// «حفظ حساب اليوم»: بعد تأكيد يُحفظ الحساب ويُقفل اليوم بكل أقسامه.
/// في اليوم المقفل تُعرض حالته فقط.
class _CloseCard extends StatelessWidget {
  const _CloseCard({required this.controller});

  final AccountsController controller;

  Future<void> _confirm(BuildContext context) async {
    final account = controller.dayAccount;
    if (account == null) {
      return;
    }
    final warnings = controller.closeWarnings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حفظ حساب اليوم؟'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SummaryLine('المطلوب من البنكجي', account.bankajiRequired),
              _SummaryLine('المطلوب منك', account.agentRequired),
              _SummaryLine('توريدتك', account.agentRemitted),
              _SummaryLine('ينتقل إلى الغد', account.agentCarryOut),
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final warning in warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: warningColor, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            warning,
                            style: const TextStyle(color: warningColor, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              const Text(
                'بعد الحفظ يُقفل اليوم بكل أقسامه (الإنتاج والتوزيع والمصروفات '
                'والمخزون) ولا يمكن تعديله.',
                style: TextStyle(fontSize: 13, color: textSecondary, height: 1.5),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey<String>('close-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            key: const ValueKey<String>('close-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('حفظ وقفل'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.closeDay();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    if (controller.isLocked) {
      return DayPanel(
        child: Row(
          children: [
            Icon(Icons.lock_outline, color: accent.main),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                controller.justClosed
                    ? 'تم حفظ حساب اليوم وقُفل.'
                    : 'حساب هذا اليوم محفوظ ومقفل، للقراءة فقط.',
                key: const ValueKey<String>('day-closed'),
                style: TextStyle(color: accent.main, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
    }
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PanelTitle('حفظ حساب اليوم'),
          const SizedBox(height: 6),
          const Text(
            'بعد الحفظ يُقفل الحساب ولا يمكن تعديله.',
            style: TextStyle(fontSize: 13, color: textSecondary),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: FilledButton(
              key: const ValueKey<String>('close-day'),
              style: FilledButton.styleFrom(
                backgroundColor: accent.main,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _confirm(context),
              child: const Text(
                'حفظ حساب اليوم',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// سطر في ملخص التأكيد: الاسم والرقم.
class _SummaryLine extends StatelessWidget {
  const _SummaryLine(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatThousands(value),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
