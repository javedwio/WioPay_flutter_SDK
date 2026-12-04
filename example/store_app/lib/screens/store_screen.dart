import 'package:flutter/material.dart';

import '../cart.dart';
import '../theme.dart';
import 'checkout_screen.dart';

class StoreScreen extends StatelessWidget {
  const StoreScreen({super.key, required this.cart, this.notice});

  final Cart cart;

  /// Message shown above the products (e.g. after a cancelled payment).
  final String? notice;

  void _openCheckout(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => CheckoutScreen(cart: cart)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text.rich(TextSpan(children: [
          TextSpan(text: '🛒  Wio ', style: TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(
            text: 'Store',
            style: TextStyle(fontWeight: FontWeight.w800, color: WioColors.blue),
          ),
        ])),
        actions: [
          ListenableBuilder(
            listenable: cart,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Badge(
                isLabelVisible: cart.count > 0,
                label: Text('${cart.count}'),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: cart.isEmpty ? null : () => _openCheckout(context),
                  icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                  label: const Text('Checkout'),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(children: [
        if (notice != null)
          MaterialBanner(
            content: Text(notice!),
            backgroundColor: WioColors.blueLight,
            actions: const [SizedBox.shrink()],
          ),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            final columns = (c.maxWidth / 320).floor().clamp(1, 3);
            return GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                mainAxisExtent: 250,
              ),
              itemCount: products.length,
              itemBuilder: (_, i) => _ProductCard(product: products[i], cart: cart),
            );
          }),
        ),
      ]),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.cart});

  final Product product;
  final Cart cart;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(product.icon, style: const TextStyle(fontSize: 40)),
              const Spacer(),
              Chip(
                label: Text(product.category, style: const TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                side: BorderSide.none,
                backgroundColor: WioColors.blueLight,
              ),
            ]),
            const SizedBox(height: 10),
            Text(product.name,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            Text(product.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: WioColors.ink3, fontSize: 13)),
            const Spacer(),
            Row(children: [
              Text(aed(product.priceMinor),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: WioColors.blue)),
              const Spacer(),
              ListenableBuilder(
                listenable: cart,
                builder: (_, _) {
                  final qty = cart.items[product] ?? 0;
                  if (qty == 0) {
                    return OutlinedButton(
                      onPressed: () => cart.add(product),
                      child: const Text('Add to cart'),
                    );
                  }
                  return Row(children: [
                    IconButton(onPressed: () => cart.remove(product), icon: const Icon(Icons.remove_circle_outline)),
                    Text('$qty', style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(onPressed: () => cart.add(product), icon: const Icon(Icons.add_circle_outline)),
                  ]);
                },
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
