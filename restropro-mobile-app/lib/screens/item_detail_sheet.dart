import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';

Future<void> showItemDetailSheet(BuildContext context, MenuItemModel item, String? imageUrl) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _ItemDetailSheet(item: item, imageUrl: imageUrl),
  );
}

class _ItemDetailSheet extends ConsumerStatefulWidget {
  final MenuItemModel item;
  final String? imageUrl;

  const _ItemDetailSheet({required this.item, this.imageUrl});

  @override
  ConsumerState<_ItemDetailSheet> createState() => _ItemDetailSheetState();
}

class _ItemDetailSheetState extends ConsumerState<_ItemDetailSheet> {
  MenuVariant? _selectedVariant;
  final Set<int> _selectedAddonIds = {};
  final TextEditingController _notesController = TextEditingController();
  int _qty = 1;

  @override
  void initState() {
    super.initState();
    if (widget.item.variants.isNotEmpty) {
      _selectedVariant = widget.item.variants.first;
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  double get _unitPrice {
    final base = _selectedVariant?.price ?? widget.item.price;
    final addons = widget.item.addons
        .where((a) => _selectedAddonIds.contains(a.id))
        .fold<double>(0, (s, a) => s + a.price);
    return base + addons;
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      expand: false,
      builder: (context, scrollCtrl) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
                Text(widget.item.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                if (widget.item.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(widget.item.description, style: TextStyle(color: Colors.grey.shade600)),
                ],

                if (widget.item.variants.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text('Choose Option', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 6),
                  ...widget.item.variants.map(
                    (v) => RadioListTile<MenuVariant>(
                      value: v,
                      groupValue: _selectedVariant,
                      contentPadding: EdgeInsets.zero,
                      title: Text(v.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      secondary: Text('\$${v.price.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      onChanged: (val) => setState(() => _selectedVariant = val),
                    ),
                  ),
                ],

                if (widget.item.addons.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('Add-ons', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 6),
                  ...widget.item.addons.map(
                    (a) => CheckboxListTile(
                      value: _selectedAddonIds.contains(a.id),
                      contentPadding: EdgeInsets.zero,
                      title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      secondary: Text('+\$${a.price.toStringAsFixed(2)}'),
                      onChanged: (checked) {
                        setState(() {
                          if (checked == true) {
                            _selectedAddonIds.add(a.id);
                          } else {
                            _selectedAddonIds.remove(a.id);
                          }
                        });
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                const Text('Special Instructions', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 8),
                TextField(
                  controller: _notesController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'No spicy, less sugar, extra napkins...',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Pinned footer with qty stepper + Add to Cart
          SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade200)),
              ),
              child: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                          icon: const Icon(Icons.remove_rounded),
                        ),
                        Text('$_qty', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        IconButton(
                          onPressed: () => setState(() => _qty++),
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: primary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: () {
                          final chosenAddons = widget.item.addons
                              .where((a) => _selectedAddonIds.contains(a.id))
                              .toList();
                          ref.read(cartProvider.notifier).addItem(
                                item: widget.item,
                                variant: _selectedVariant,
                                addons: chosenAddons,
                                quantity: _qty,
                                notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
                              );
                          Navigator.pop(context);
                        },
                        child: Text(
                          'Add to Cart • \$${(_unitPrice * _qty).toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
