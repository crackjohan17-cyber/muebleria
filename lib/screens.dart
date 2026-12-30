import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'sales.dart';

const wood = Color(0xFF7A4B27), ink = Color(0xFF241A14), beige = Color(0xFFF4EDE2);
const red = Color(0xFFB3261E), green = Color(0xFF2E6B34), grey = Color(0xFF555555);
final db = Supabase.instance.client;
typedef Item = Map<String, dynamic>;

void say(BuildContext c, String m) => ScaffoldMessenger.of(c)
    .showSnackBar(SnackBar(content: Text(m, style: const TextStyle(fontSize: 18))));

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(), pass = TextEditingController();
  bool busy = false;

  Future<void> enter() async {
    setState(() => busy = true);
    try {
      await db.auth.signInWithPassword(email: email.text.trim(), password: pass.text);
    } catch (_) {
      if (mounted) say(context, 'No se pudo entrar. Revisa correo, contraseña e internet.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const SizedBox(height: 60),
            const Icon(Icons.chair, size: 90, color: wood),
            const SizedBox(height: 32),
            TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Correo')),
            const SizedBox(height: 16),
            TextField(
                controller: pass,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Contraseña')),
            const SizedBox(height: 24),
            FilledButton(onPressed: busy ? null : enter, child: const Text('ENTRAR')),
          ]),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  List<Item> items = [];
  bool loading = true, failed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final rows = await db.from('stock').select().order('name', ascending: true);
      if (!mounted) return;
      setState(() {
        items = List<Item>.from(rows);
        loading = failed = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }

  void go(int i) {
    setState(() => tab = i);
    load();
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Inicio', 'Agregar muebles', 'Mueble vendido', 'Mis ganancias', 'Mi stock'];
    const icons = [Icons.home, Icons.add_box, Icons.sell, Icons.payments, Icons.chair];
    const short = ['Inicio', 'Agregar', 'Vender', 'Ganancias', 'Stock'];
    final pages = [
      Home(items, go),
      AddScreen(items, load),
      SellScreen(items, load),
      const ProfitScreen(),
      InventoryCenter(items, load),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(titles[tab]), backgroundColor: ink, foregroundColor: Colors.white),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              if (failed)
                ListTile(
                    tileColor: Colors.white,
                    title: const Text('Sin conexión. Toca para reintentar.'),
                    onTap: load),
              Expanded(child: pages[tab]),
            ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: go,
        destinations: [
          for (var i = 0; i < 5; i++) NavigationDestination(icon: Icon(icons[i]), label: short[i])
        ],
      ),
    );
  }
}

class Home extends StatelessWidget {
  final List<Item> items;
  final void Function(int) go;
  const Home(this.items, this.go, {super.key});

  Widget fact(String label, int n, Color c) => Card(
      color: Colors.white,
      child: ListTile(
          title: Text(label),
          trailing: Text('$n', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: c))));

  Widget big(IconData icon, String label, int tab) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FilledButton.icon(onPressed: () => go(tab), icon: Icon(icon), label: Text(label)));

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        fact('Muebles disponibles', items.fold(0, (s, e) => s + (e['units'] as int)), ink),
        fact('Con stock bajo', items.where((e) => e['units'] == 1).length, red),
        fact('Agotados', items.where((e) => e['units'] == 0).length, grey),
        const Summary(),
        big(Icons.add_box, 'Agregar muebles', 1),
        big(Icons.sell, 'Registrar una venta', 2),
        big(Icons.payments, 'Consultar ganancias', 3),
        big(Icons.chair, 'Consultar stock', 4),
      ]);
}

class AddScreen extends StatefulWidget {
  final List<Item> items;
  final Future<void> Function() reload;
  const AddScreen(this.items, this.reload, {super.key});
  @override
  State<AddScreen> createState() => _AddState();
}

class _AddState extends State<AddScreen> {
  final name = TextEditingController(), cost = TextEditingController(), qty = TextEditingController();
  bool existing = false, busy = false;
  String? pickedId, requestId;
  DateTime purchaseDay = today();

  String norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Future<bool> ask(String title, String body, String yes) async =>
      await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(title: Text(title), content: Text(body), actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
              ])) ??
      false;

  Future<void> save() async {
    final c = double.tryParse(cost.text.replaceAll(',', '.'));
    final q = int.tryParse(qty.text);
    final n = name.text.trim();
    final picked = widget.items.where((e) => e['id'] == pickedId).firstOrNull;
    if ((existing ? picked == null : n.isEmpty) || c == null || q == null || q <= 0) {
      say(context, 'Completa todos los datos.');
      return;
    }
    setState(() => busy = true);
    try {
      if (!existing) {
        final same = widget.items.where((e) => norm(e['name']) == norm(n)).firstOrNull;
        if (same != null) {
          if (await ask('Ese mueble ya existe', '¿Agregar unidades a "${same['name']}"?', 'Sí')) {
            existing = true;
            pickedId = same['id'];
          }
          return;
        }
      }
      final label = existing ? picked!['name'] : n;
      if (!await ask('¿Guardar?',
          '$label\nCantidad: $q\nCosto por unidad: \$${c.toStringAsFixed(2)}\nFecha: ${displayDate(purchaseDay)}', 'Guardar')) {
        return;
      }
      await db.rpc('add_stock_dated', params: {
        'p_day': iso(purchaseDay),
        'p_request': requestId ??= const Uuid().v4(),
        'p_qty': q,
        'p_cost': c,
        'p_name': existing ? null : n,
        'p_product': existing ? pickedId : null,
      });
      requestId = pickedId = null;
      purchaseDay = today();
      name.clear();
      cost.clear();
      qty.clear();
      if (mounted) say(context, 'Guardado correctamente.');
      await widget.reload();
    } catch (_) {
      if (mounted) say(context, 'No se pudo guardar. Revisa internet e intenta otra vez.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(TextEditingController c, String label, {bool number = false, bool money = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TextField(
          controller: c,
          onChanged: (_) => requestId = null,
          keyboardType: number || money
              ? TextInputType.numberWithOptions(decimal: money)
              : TextInputType.text,
          inputFormatters: [
            if (number) FilteringTextInputFormatter.digitsOnly,
            if (money)
              TextInputFormatter.withFunction((a, b) =>
                  RegExp(r'^\d*([.,]\d{0,2})?$').hasMatch(b.text) ? b : a),
          ],
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Mueble nuevo')),
            ButtonSegment(value: true, label: Text('Ya existe')),
          ],
          selected: {existing},
          onSelectionChanged: (s) => setState(() {
            existing = s.first;
            requestId = null;
          }),
        ),
        if (existing)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: DropdownMenu<String>(
              initialSelection: pickedId,
              expandedInsets: EdgeInsets.zero,
              enableFilter: true,
              requestFocusOnTap: true,
              menuHeight: 300,
              label: const Text('Buscar mueble'),
              onSelected: (v) {
                pickedId = v;
                requestId = null;
              },
              dropdownMenuEntries: [
                for (final e in widget.items)
                  DropdownMenuEntry(value: e['id'] as String, label: '${e['name']} (${e['units']})')
              ],
            ),
          )
        else
          field(name, 'Nombre del mueble'),
        field(cost, 'Costo de compra por unidad (\$)', money: true),
        field(qty, 'Cantidad', number: true),
        const SizedBox(height: 16),
        MovementDate(
          label: 'Fecha de compra',
          value: purchaseDay,
          enabled: !busy,
          onChanged: (d) => setState(() {
            purchaseDay = d;
            requestId = null;
          }),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: busy ? null : save, child: const Text('GUARDAR MUEBLE')),
      ]);
}

class StockScreen extends StatefulWidget {
  final List<Item> items;
  final Future<void> Function() reload;
  const StockScreen(this.items, this.reload, {super.key});
  @override
  State<StockScreen> createState() => _StockState();
}

class _StockState extends State<StockScreen> {
  String query = '';

  Future<void> remove(Item item) async {
    try {
      final lot = await db
          .from('lots')
          .select()
          .eq('product_id', item['id'])
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false)
          .limit(1)
          .single();
      if (!mounted) return;
      if (lot['remaining'] != lot['quantity']) {
        say(context, 'Ya se vendieron unidades de esa compra. Anula primero la venta.');
        return;
      }
      if (!await confirm(
          context,
          '${item['name']}\nBorrar lo último que agregaste:\n'
          'Unidades: ${lot['quantity']}\nCosto de cada una: ${usd(lot['unit_cost'])}',
          'Borrar')) {
        return;
      }
      await db.rpc('delete_lot', params: {'p_lot': lot['id']});
      await widget.reload();
      if (mounted) say(context, 'Borrado.');
    } catch (_) {
      if (mounted) say(context, 'No se pudo borrar.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.items
        .where((e) => (e['name'] as String).toLowerCase().contains(query.toLowerCase()))
        .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(labelText: 'Buscar', prefixIcon: Icon(Icons.search))),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: list.length,
          itemBuilder: (_, i) {
            final units = list[i]['units'] as int;
            final (label, color) = switch (units) {
              0 => ('AGOTADO', grey),
              1 => ('STOCK BAJO', red),
              _ => ('DISPONIBLE', green),
            };
            return Card(
              color: Colors.white,
              child: ListTile(
                leading: Icon(units == 1 ? Icons.warning : Icons.chair, color: color),
                title: Text(list[i]['name']),
                trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: 'Borrar',
                    onPressed: () => remove(list[i])),
                subtitle: Text('Unidades: $units. $label',
                    style: TextStyle(color: color, fontWeight: FontWeight.bold)),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

String displayDate(DateTime d) =>
    iso(d).split('-').reversed.join('/');

class MovementDate extends StatelessWidget {
  final String label;
  final DateTime value;
  final bool enabled;
  final ValueChanged<DateTime> onChanged;

  const MovementDate({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: ListTile(
        enabled: enabled,
        leading: const Icon(
          Icons.calendar_month,
          color: wood,
          size: 32,
        ),
        title: Text(label),
        subtitle: Text(
          displayDate(value),
          style: const TextStyle(
            fontSize: 20,
            color: wood,
            fontWeight: FontWeight.bold,
          ),
        ),
        trailing: const Icon(Icons.edit_calendar),
        onTap: !enabled ? null : () async {
          final d = await showDatePicker(
            context: context,
            initialDate: value,
            firstDate: DateTime(2000),
            lastDate: today(),
            currentDate: today(),
            helpText: 'Selecciona la fecha',
            cancelText: 'Cancelar',
            confirmText: 'Aceptar',
          );
          if (d != null && context.mounted) {
            onChanged(DateTime.utc(d.year,d.month,d.day));
          }
        },
      ),
    );
  }
}

class InventoryCenter extends StatefulWidget {
  final List<Item> items;
  final Future<void> Function() reload;

  const InventoryCenter(
    this.items,
    this.reload, {
    super.key,
  });

  @override
  State<InventoryCenter> createState() =>
      _InventoryCenterState();
}

class _InventoryCenterState extends State<InventoryCenter> {
  int section = 0;
  DateTime? selectedDay;
  String query = '';

  final searchController = TextEditingController();

  Future<List<Item>>? data;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<List<Item>> loadHistory(
    int mode,
    DateTime? day,
  ) async {
    final all = <Item>[];
    var offset = 0;

    while (true) {
      var q = db.from('inventory_history').select();

      if (mode == 1) {
        q = q.eq('kind','Compra');
      }

      if (mode == 2) {
        q = q.eq('kind','Venta');
      }

      if (day != null) {
        q = q.eq('day',iso(day));
      }

      final rows = await q
          .order('day',ascending: false)
          .order('created_at',ascending: false)
          .order('movement_id',ascending: false)
          .range(offset,offset + 249);

      if (rows.isEmpty) break;

      all.addAll(List<Item>.from(rows));
      offset += rows.length;
    }

    return all;
  }

  void refreshHistory() {
    setState(() {
      data = loadHistory(section,selectedDay);
    });
  }

  void chooseSection(int i) {
    setState(() {
      section = i;
      if (i != 0) {
        data = loadHistory(i,selectedDay);
      }
    });
  }

  Future<void> pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: selectedDay ?? today(),
      currentDate: today(),
      firstDate: DateTime(2000),
      lastDate: today(),
      helpText: 'Ver movimientos del día',
      cancelText: 'Cancelar',
      confirmText: 'Ver movimientos',
    );

    if (d == null || !mounted) return;

    setState(() {
      selectedDay = DateTime.utc(d.year,d.month,d.day);
      data = loadHistory(section,selectedDay);
    });
  }

  Widget amountCard(
    String title,
    String value,
    Color color,
    IconData icon,
  ) {
    return Card(
      color: color.withAlpha(19),
      elevation: 0,
      child: ListTile(
        leading: Icon(icon,color: color),
        title: Text(title),
        subtitle: Text(
          value,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 23,
          ),
        ),
      ),
    );
  }

  Widget movement(Item e) {
    final purchase = e['kind'] == 'Compra';
    final color = purchase ? green : red;

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.symmetric(
        horizontal: 4,
        vertical: 5,
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CircleAvatar(
                backgroundColor: color.withAlpha(22),
                child: Icon(
                  purchase
                      ? Icons.add_shopping_cart
                      : Icons.sell,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  e['name'].toString(),
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Text(
              purchase ? 'COMPRA' : 'VENTA',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 5),
            Text('Cantidad: ${e['units']}'),
            if (purchase)
              Text(
                'Costo unitario: ${usd(
                  (e['amount'] as num) / (e['units'] as num)
                )}',
              ),
            if (!purchase) ...[
              Text('Costo: ${usd(e['cost'])}'),
              Text(
                'Ganancia: ${usd(e['profit'])}',
                style: TextStyle(
                  color: (e['profit'] as num) >= 0
                      ? green
                      : red,
                ),
              ),
            ],
            const Divider(),
            Text(
              'Total: ${usd(e['amount'])}',
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget history() {
    return FutureBuilder<List<Item>>(
      future: data,
      builder: (context,snapshot) {
        if (snapshot.connectionState !=
            ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No se pudo cargar el historial.'),
                TextButton(
                  onPressed: refreshHistory,
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          );
        }

        final rows = (snapshot.data ?? <Item>[])
            .where((e) => e['name']
                .toString()
                .toLowerCase()
                .contains(query.trim().toLowerCase()))
            .toList();

        final buys = rows
            .where((e) => e['kind'] == 'Compra')
            .toList();

        final sells = rows
            .where((e) => e['kind'] == 'Venta')
            .toList();

        return RefreshIndicator(
          onRefresh: () async {
            refreshHistory();
            try {
              await data;
            } catch (_) {}
          },
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12,4,12,24),
            itemCount: rows.length + 1,
            itemBuilder: (context,i) {
              if (i == 0) {
                return Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.stretch,
                  children: [
                    if (section != 2)
                      amountCard(
                        'Compras · ${total(buys,'units')} unidades',
                        usd(total(buys,'amount')),
                        green,
                        Icons.shopping_cart,
                      ),
                    if (section != 1) ...[
                      amountCard(
                        'Ventas · ${total(sells,'units')} unidades',
                        usd(total(sells,'amount')),
                        red,
                        Icons.sell,
                      ),
                      amountCard(
                        'Ganancia bruta',
                        usd(total(sells,'profit')),
                        wood,
                        Icons.payments,
                      ),
                    ],
                    if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No hay movimientos para esta selección.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                );
              }

              final index = i - 1;
              final e = rows[index];

              final newDay = index == 0 ||
                  e['day'] != rows[index-1]['day'];

              return Column(
                crossAxisAlignment:
                    CrossAxisAlignment.stretch,
                children: [
                  if (newDay)
                    Container(
                      margin: const EdgeInsets.only(
                        top: 15,
                        bottom: 5,
                      ),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: ink,
                        borderRadius:
                            BorderRadius.circular(12),
                      ),
                      child: Text(
                        displayDate(
                          DateTime.parse(e['day'].toString()),
                        ),
                        style: const TextStyle(
                          fontSize: 18,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  movement(e),
                ],
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const labels = [
      'Stock actual',
      'Compras',
      'Ventas',
      'Movimientos',
    ];

    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(labels[i]),
                selected: section == i,
                onSelected: (_) => chooseSection(i),
              ),
            ),
        ]),
      ),

      if (section == 0)
        Expanded(
          child: StockScreen(widget.items,widget.reload),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
          ),
          child: TextField(
            controller: searchController,
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Buscar mueble',
            ),
          ),
        ),

        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: pickDate,
              icon: const Icon(Icons.calendar_month),
              label: Text(
                selectedDay == null
                    ? 'Ver por fecha'
                    : displayDate(selectedDay!),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  selectedDay = null;
                  query = '';
                  searchController.clear();
                  data = loadHistory(section,null);
                });
              },
              icon: const Icon(Icons.list_alt),
              label: const Text('Ver todos'),
            ),
          ],
        ),

        Expanded(child: history()),
      ],
    ]);
  }
}