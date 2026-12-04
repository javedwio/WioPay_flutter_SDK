import 'package:flutter/foundation.dart';

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.description,
    required this.priceMinor,
    required this.icon,
    required this.category,
  });

  final int id;
  final String name;
  final String description;

  /// In fils (AED 449.00 → 44900).
  final int priceMinor;
  final String icon;
  final String category;
}

const products = [
  Product(id: 1, name: 'Wio AirBuds Pro', description: 'Active noise cancellation, 30-hour battery, wireless charging case', priceMinor: 44900, icon: '🎧', category: 'Audio'),
  Product(id: 2, name: 'Wio SmartWatch Ultra', description: 'Health & GPS tracking, AMOLED display, 7-day battery life', priceMinor: 79900, icon: '⌚', category: 'Wearables'),
  Product(id: 3, name: 'Wio Power Hub 20K', description: '20,000mAh capacity, 65W GaN fast charging, dual USB-C', priceMinor: 19900, icon: '🔋', category: 'Accessories'),
  Product(id: 4, name: 'Wio Smart Speaker', description: '360° Hi-Fi audio, built-in voice assistant, smart home hub', priceMinor: 34900, icon: '🔊', category: 'Smart Home'),
  Product(id: 5, name: 'Wio Laptop Stand Pro', description: 'Aircraft-grade aluminum, adjustable height, ultra-portable', priceMinor: 14900, icon: '💻', category: 'Accessories'),
  Product(id: 6, name: 'Wio USB-C Hub 8-in-1', description: '4K HDMI, 100W PD, SD card, Gigabit Ethernet, 3× USB-A', priceMinor: 29900, icon: '🔌', category: 'Accessories'),
];

class Cart extends ChangeNotifier {
  final Map<Product, int> _items = {};

  Map<Product, int> get items => Map.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;
  int get count => _items.values.fold(0, (a, b) => a + b);
  int get totalMinor =>
      _items.entries.fold(0, (s, e) => s + e.key.priceMinor * e.value);

  void add(Product p) {
    _items[p] = (_items[p] ?? 0) + 1;
    notifyListeners();
  }

  void remove(Product p) {
    final q = (_items[p] ?? 0) - 1;
    if (q <= 0) {
      _items.remove(p);
    } else {
      _items[p] = q;
    }
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
}
