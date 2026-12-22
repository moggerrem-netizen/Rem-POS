import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyShopPosApp());
}

String formatKs(num amount) => '${NumberFormat('#,##0').format(amount)} ကျပ်';

class MyShopPosApp extends StatelessWidget {
  const MyShopPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Shop POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const PosHomePage(),
    );
  }
}

class DbHelper {
  static Database? _db;

  static Future<Database> get db async {
    _db ??= await _initDb();
    return _db!;
  }

  static Future<Database> _initDb() async {
    final dbPath = p.join(await getDatabasesPath(), 'my_shop_pos.db');
    return openDatabase(
      dbPath,
      version: 1,
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE products (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            cost_price REAL NOT NULL,
            sale_price REAL NOT NULL,
            stock_qty REAL NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE sales (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            items_summary TEXT NOT NULL,
            total REAL NOT NULL,
            payment_method TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');

        // နမူနာ ကုန်ပစ္စည်းများ
        await database.insert('products', {
          'name': 'ရေသန့် 1L',
          'cost_price': 400,
          'sale_price': 600,
          'stock_qty': 50,
        });
        await database.insert('products', {
          'name': 'ကော်ဖီမစ်ထုပ်',
          'cost_price': 200,
          'sale_price': 350,
          'stock_qty': 100,
        });
        await database.insert('products', {
          'name': 'ခေါက်ဆွဲခြောက်',
          'cost_price': 550,
          'sale_price': 750,
          'stock_qty': 40,
        });
      },
    );
  }

  static Future<List>> getProducts() async {
    final database = await db;
    return database.query('products', orderBy: 'id DESC');
  }

  static Future<int> addProduct(Map<String, dynamic> data) async {
    final database = await db;
    return database.insert('products', data);
  }

  static Future<int> deleteProduct(int id) async {
    final database = await db;
    return database.delete('products', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> recordSale({
    required Map<int, int> cart,
    required List> products,
    required double total,
    required String paymentMethod,
  }) async {
    final database = await db;
    final summaryParts = <String>[];

    await database.transaction((txn) async {
      for (final entry in cart.entries) {
        final product = products.firstWhere((item) => item['id'] == entry.key);
        final currentStock = (product['stock_qty'] as num).toDouble();
        final newStock = currentStock - entry.value;

        summaryParts.add('${product['name']} x${entry.value}');

        await txn.update(
          'products',
          {'stock_qty': newStock},
          where: 'id = ?',
          whereArgs: [entry.key],
        );
      }

      await txn.insert('sales', {
        'items_summary': summaryParts.join(', '),
        'total': total,
        'payment_method': paymentMethod,
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  static Future<List>> getSales() async {
    final database = await db;
    return database.query('sales', orderBy: 'id DESC');
  }
}

class PosHomePage extends StatefulWidget {
  const PosHomePage({super.key});

  @override
  State<PosHomePage> createState() => _PosHomePageState();
}

class _PosHomePageState extends State<PosHomePage> {
  int _tabIndex = 0;
  List> _products = [];
  List> _sales = [];
  final Map<int, int> _cart = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final products = await DbHelper.getProducts();
    final sales = await DbHelper.getSales();
    if (!mounted) return;
    setState(() {
      _products = products;
      _sales = sales;
      _loading = false;
    });
  }

  double get _cartTotal {
    double sum = 0;
    for (final entry in _cart.entries) {
      final matches = _products.where((item) => item['id'] == entry.key);
      if (matches.isNotEmpty) {
        sum += (matches.first['sale_price'] as num).toDouble() * entry.value;
      }
    }
    return sum;
  }

  void _addToCart(int productId) {
    setState(() {
      _cart[productId] = (_cart[productId] ?? 0) + 1;
    });
  }

  void _removeFromCart(int productId) {
    setState(() {
      final qty = (_cart[productId] ?? 0) - 1;
      if (qty <= 0) {
        _cart.remove(productId);
      } else {
        _cart[productId] = qty;
      }
    });
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
    String paymentMethod = 'လက်ငင်း';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('ငွေရှင်းမည်'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'စုစုပေါင်း: ${formatKs(_cartTotal)}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text('ငွေပေးချေမှု ပုံစံ'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: ['လက်ငင်း', 'KBZPay', 'WavePay', 'အကြွေး']
                    .map(
                      (method) => ChoiceChip(
                        label: Text(method),
                        selected: paymentMethod == method,
                        onSelected: (_) {
                          setDialogState(() => paymentMethod = method);
                        },
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('မလုပ်တော့ပါ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('အတည်ပြုမည်'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await DbHelper.recordSale(
        cart: _cart,
        products: _products,
        total: _cartTotal,
        paymentMethod: paymentMethod,
      );
      _cart.clear();
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('အရောင်းမှတ်တမ်း သိမ်းပြီးပါပြီ')),
      );
    }
  }

  Future<void> _showAddProductDialog() async {
    final nameCtrl = TextEditingController();
    final costCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final stockCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ကုန်ပစ္စည်းအသစ် ထည့်မည်'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'ပစ္စည်းအမည်'),
              ),
              TextField(
                controller: costCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'အဝယ်ဈေး (ကျပ်)'),
              ),
              TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'အရောင်းဈေး (ကျပ်)'),
              ),
              TextField(
                controller: stockCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'လက်ကျန်အရေအတွက်'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ပိတ်မည်'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('သိမ်းမည်'),
          ),
        ],
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      await DbHelper.addProduct({
        'name': nameCtrl.text.trim(),
        'cost_price': double.tryParse(costCtrl.text) ?? 0,
        'sale_price': double.tryParse(priceCtrl.text) ?? 0,
        'stock_qty': double.tryParse(stockCtrl.text) ?? 0,
      });
      await _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['အရောင်း (POS)', 'ကုန်ပစ္စည်းများ', 'အစီရင်ခံစာ'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(
              index: _tabIndex,
              children: [
                _buildPosTab(),
                _buildProductsTab(),
                _buildReportsTab(),
              ],
            ),
      floatingActionButton: _tabIndex == 1
          ? FloatingActionButton.extended(
              onPressed: _showAddProductDialog,
              icon: const Icon(Icons.add),
              label: const Text('ပစ္စည်းထည့်'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (index) => setState(() => _tabIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.point_of_sale),
            label: 'အရောင်း',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2),
            label: 'ကုန်ပစ္စည်း',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart),
            label: 'စာရင်း',
          ),
        ],
      ),
    );
  }

  Widget _buildPosTab() {
    return Column(
      children: [
        Expanded(
          child: _products.isEmpty
              ? const Center(child: Text('ကုန်ပစ္စည်း မရှိသေးပါ'))
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: _products.length,
                  itemBuilder: (ctx, i) {
                    final item = _products[i];
                    final id = item['id'] as int;
                    final qtyInCart = _cart[id] ?? 0;
                    return Card(
                      child: ListTile(
                        title: Text(item['name'].toString()),
                        subtitle: Text(
                          '${formatKs(item['sale_price'] as num)}  •  လက်ကျန်: ${(item['stock_qty'] as num).toInt()}',
                        ),
                        trailing: qtyInCart == 0
                            ? FilledButton.tonal(
                                onPressed: () => _addToCart(id),
                                child: const Text('ထည့်မည်'),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () => _removeFromCart(id),
                                    icon: const Icon(Icons.remove_circle_outline),
                                  ),
                                  Text(
                                    '$qtyInCart',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => _addToCart(id),
                                    icon: const Icon(Icons.add_circle_outline),
                                  ),
                                ],
                              ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black12)],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ကျသင့်ငွေ'),
                  Text(
                    formatKs(_cartTotal),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: _cart.isEmpty ? null : _checkout,
                icon: const Icon(Icons.check),
                label: const Text('ငွေရှင်းမည်'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProductsTab() {
    if (_products.isEmpty) {
      return const Center(child: Text('ပစ္စည်းအသစ် ထည့်သွင်းပါ'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: _products.length,
      itemBuilder: (ctx, i) {
        final item = _products[i];
        return Card(
          child: ListTile(
            title: Text(item['name'].toString()),
            subtitle: Text(
              'အဝယ်: ${formatKs(item['cost_price'] as num)} | အရောင်း: ${formatKs(item['sale_price'] as num)}\nလက်ကျန်: ${(item['stock_qty'] as num).toInt()}',
            ),
            isThreeLine: true,
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: () async {
                await DbHelper.deleteProduct(item['id'] as int);
                await _loadData();
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildReportsTab() {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final todaySales = _sales
        .where((s) => s['created_at'].toString().startsWith(today))
        .toList();
    final todayTotal = todaySales.fold<double>(
      0,
      (sum, s) => sum + (s['total'] as num).toDouble(),
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ယနေ့ အရောင်းစုစုပေါင်း'),
                      const SizedBox(height: 4),
                      Text(
                        formatKs(todayTotal),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Text('ပြေစာ: ${todaySales.length} စောင်'),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _sales.isEmpty
              ? const Center(child: Text('အရောင်းမှတ်တမ်း မရှိသေးပါ'))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: _sales.length,
                  itemBuilder: (ctx, i) {
                    final sale = _sales[i];
                    final dt = DateTime.tryParse(sale['created_at'].toString());
                    final timeText = dt == null
                        ? ''
                        : DateFormat('yyyy-MM-dd HH:mm').format(dt);
                    return Card(
                      child: ListTile(
                        title: Text(sale['items_summary'].toString()),
                        subtitle: Text('$timeText • ${sale['payment_method']}'),
                        trailing: Text(
                          formatKs(sale['total'] as num),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
