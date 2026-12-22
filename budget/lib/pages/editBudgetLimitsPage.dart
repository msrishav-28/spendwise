import 'dart:async';

import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/categoryLimits.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class EditBudgetLimitsPage extends StatefulWidget {
  const EditBudgetLimitsPage(
      {required this.budget, this.currentIsAbsoluteSpendingLimit, Key? key})
      : super(key: key);
  final Budget budget;
  final bool? currentIsAbsoluteSpendingLimit;

  @override
  State<EditBudgetLimitsPage> createState() => _EditBudgetLimitsPageState();
}

class _EditBudgetLimitsPageState extends State<EditBudgetLimitsPage> {
  late bool selectedIsAbsoluteSpendingLimit =
      widget.currentIsAbsoluteSpendingLimit ??
          widget.budget.isAbsoluteSpendingLimit;
  bool _isTogglingLimit = false;
  Timer? _initTimer;

  @override
  void initState() {
    super.initState();
    _initTimer = Timer(Duration.zero, () async {
      if (!mounted) return;
      await database.fixWanderingCategoryLimitsInBudget(
        allWallets: Provider.of<AllWallets>(context, listen: false),
      );
    });
  }

  @override
  void dispose() {
    _initTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    double budgetAmount = budgetAmountToPrimaryCurrency(
        Provider.of<AllWallets>(context, listen: true), widget.budget);

    return PageFramework(
      dragDownToDismiss: true,
      title: widget.budget.income == true
          ? "saving-goals".tr()
          : "spending-goals".tr(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
                horizontal: getHorizontalPaddingConstrained(context)),
            child: SettingsContainerDropdown(
              title: widget.budget.income == true
                  ? "saving-limit-type".tr()
                  : "spending-limit-type".tr(),
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.confirmation_num_outlined
                  : Icons.confirmation_num_rounded,
              initial: selectedIsAbsoluteSpendingLimit.toString(),
              items: ["true", "false"],
              onChanged: (value) async {
                if (_isTogglingLimit) return;
                bool result = value == "true";
                if (result != selectedIsAbsoluteSpendingLimit) {
                  _isTogglingLimit = true;
                  try {
                    await database
                        .toggleAbsolutePercentSpendingCategoryBudgetLimits(
                      Provider.of<AllWallets>(context, listen: false),
                      widget.budget.budgetPk,
                      budgetAmount,
                      !result,
                    );
                    await database.createOrUpdateBudget(widget.budget
                        .copyWith(isAbsoluteSpendingLimit: result));
                    if (!mounted) return;
                    setState(() {
                      selectedIsAbsoluteSpendingLimit = result;
                    });
                  } finally {
                    _isTogglingLimit = false;
                  }
                }
              },
              getLabel: (item) {
                if (item == "true") return "amount".tr().capitalizeFirst;
                if (item == "false") return "percent".tr().capitalizeFirst;
              },
            ),
          ),
        ),
        SliverToBoxAdapter(child: HorizontalBreak()),
        CategoryLimits(
          isIncomeBudget: widget.budget.income,
          isAbsoluteSpendingLimit: selectedIsAbsoluteSpendingLimit,
          categoryFks: widget.budget.categoryFks,
          categoryFksExclude: widget.budget.categoryFksExclude,
          budgetPk: widget.budget.budgetPk,
          budgetLimit: budgetAmount,
          showAddCategoryButton: (widget.budget.categoryFks == null ||
              widget.budget.categoryFks?.isEmpty == true),
        ),
      ],
    );
  }
}
