import 'dart:math';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'screens.dart';

DateTime today() {
  final n = DateTime.now().toUtc().subtract(const Duration(hours: 5)); // Ecuador
  return DateTime.utc(n.year, n.month, n.day);
}

String iso(DateTime d) => d.toIso8601String().substring(0, 10);
String usd(num v) => '\$${v.toStringAsFixed(2)}';
num total(List<Item> r, String k) => r.fold<num>(0, (s, e) => s + (e[k] as num));

Future<List<Item>> report([DateTime? from, DateTime? to]) async =>
    List<Item>.from(await db.rpc('report', params: {
      'p_from': from == null ? null : iso(from),
      'p_to': to == null ? null : iso(to)
    }));

(DateTime, DateTime) period(int i) {
  final t = today();
  return switch (i) {
    0 => (t, t),
    1 => (t.subtract(Duration(days: t.weekday - 1)), t),
    2 => (DateTime.utc(t.year, t.month), t),
    _ => (DateTime.utc(t.year), t),
  };
}

Widget line(String a, String b) => Card(
    color: Colors.white,
    child: ListTile(
        title: Text(a),
        trailing: Text(b, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))));

Widget wait(AsyncSnapshot s) => Center(
    child: s.hasError
        ? const Text('No se pudo cargar. Revisa internet.')
        : const CircularProgressIndicator());

Future<bool> confirm(BuildContext context, String text, String yes) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(content: Text(text), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
            ])) ??
    false;

Future<void> open(BuildContext c, Widget page) =>
    Navigator.push(c, MaterialPageRoute(builder: (_) => page));

class Summary extends StatelessWidget {
  const Summary({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder<List<List<Item>>>(
      future: Future.wait([
        report(),
        for (var i = 0; i < 3; i++) report(period(i).$1, period(i).$2)
      ]),
      builder: (_, s) {
        final d = s.data;
        if (d == null) return wait(s);
        String gain(int i) => usd(total(d[i], 'sales') - total(d[i], 'cost'));
        return Column(children: [
          line('Muebles vendidos', '${total(d[0], 'units')}'),
          line('Ganancia de hoy', gain(1)),
          line('Ganancia de la semana', gain(2)),
          line('Ganancia del mes', gain(3)),
        ]);
      });
}

class SellScreen extends StatefulWidget {
  final List<Item> items;
  final Future<void> Function() reload;
  const SellScreen(this.items, this.reload, {super.key});
  @override
  State<SellScreen> createState() => _SellState();
}

class _SellState extends State<SellScreen> {
  String query = '';
  Future<void> show(Widget page) async {
    await open(context, page);
    await widget.reload();
  }

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(12), children: [
        FilledButton(
            onPressed: () => show(const HistoryPage()),
            child: const Text('VER HISTORIAL DE VENTAS')),
        const SizedBox(height: 12),
        TextField(
            onChanged: (v) => setState(() => query = v.toLowerCase()),
            decoration: const InputDecoration(labelText: 'Buscar mueble')),
        for (final e in widget.items)
          if (e['units'] > 0 && (e['name'] as String).toLowerCase().contains(query))
            Card(
                color: Colors.white,
                child: ListTile(
                    title: Text(e['name']),
                    subtitle: Text('Disponibles: ${e['units']}'),
                    onTap: () => show(SellForm(e)))),
      ]);
}

class SellForm extends StatefulWidget {
  final Item item;
  const SellForm(this.item, {super.key});
  @override
  State<SellForm> createState() => _FormState();
}

class _FormState extends State<SellForm> {
  String request = const Uuid().v4();
  DateTime saleDay = today();
  late final prices =
      List.generate(widget.item['units'] as int, (_) => TextEditingController());
  int qty = 1;
  bool different = false, busy = false;

  Future<void> save() async {
    final values = [
      for (var i = 0; i < qty; i++)
        double.tryParse(prices[different ? i : 0].text.trim().replaceAll(',', '.'))
    ];
    if (values.any((v) => v == null || !v.isFinite || v < 0)) {
      say(context, 'Escribe el precio de venta.');
      return;
    }
    setState(() => busy = true);
    try {
      final lots = await db
          .from('lots')
          .select('remaining,unit_cost')
          .eq('product_id', widget.item['id'])
          .gt('remaining', 0)
          .isFilter('deleted_at', null)
          .lte('purchase_date', iso(saleDay))
          .order('purchase_date', ascending: true)
          .order('created_at', ascending: true)
          .order('id', ascending: true);
      var left = qty;
      num cost = 0;
      for (final l in lots) {
        final n = min(left, l['remaining'] as int);
        cost += n * (l['unit_cost'] as num);
        left -= n;
      }
      if (left > 0) {
        if (mounted) {
          say(context,
            'No hay suficientes unidades disponibles para esa fecha.');
        }
        return;
      }
      final sum = values.fold<double>(0, (s, v) => s + v!);
      if (!mounted) return;
      if (!await confirm(
          context,
          '${widget.item['name']}\nFecha: ${displayDate(saleDay)}\nUnidades: $qty\nVenta: ${usd(sum)}\n'
          'Costo: ${usd(cost)}\nGanancia: ${usd(sum - cost)}',
          'CONFIRMAR VENTA')) {
        return;
      }
      await db.rpc('sell_dated', params: {
        'p_day': iso(saleDay),
        'p_request': request,
        'p_product': widget.item['id'],
        'p_prices': values
      });
      if (!mounted) return;
      say(context, 'Venta registrada.');
      Navigator.pop(context);
    } catch (_) {
      if (mounted) say(context, 'No se pudo confirmar. Revisa internet e intenta otra vez.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.item['name'])),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        MovementDate(
          label: 'Fecha de venta',
          value: saleDay,
          enabled: !busy,
          onChanged: (d) => setState(() {
            saleDay = d;
            request = const Uuid().v4();
          }),
        ),
        const SizedBox(height: 20),
        const Text('¿Cuántas unidades vendiste?'),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton.filled(
              iconSize: 36,
              onPressed: qty > 1 ? () => setState(() => qty--) : null,
              icon: const Icon(Icons.remove)),
          Padding(
              padding: const EdgeInsets.all(20),
              child: Text('$qty', style: const TextStyle(fontSize: 36))),
          IconButton.filled(
              iconSize: 36,
              onPressed: qty < prices.length ? () => setState(() => qty++) : null,
              icon: const Icon(Icons.add)),
        ]),
        if (qty > 1)
          SwitchListTile(
              title: const Text('Precios diferentes'),
              value: different,
              onChanged: (v) => setState(() => different = v)),
        for (var i = 0; i < (different && qty > 1 ? qty : 1); i++)
          Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextField(
                  controller: prices[i],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: different && qty > 1
                          ? 'Precio de la unidad ${i + 1} (\$)'
                          : 'Precio de cada unidad (\$)'))),
        const SizedBox(height: 24),
        FilledButton(onPressed: busy ? null : save, child: const Text('VER RESUMEN')),
      ]));
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryState();
}

class _HistoryState extends State<HistoryPage> {
  late Future<List<Item>> data = report();
  String query = '';

  Future<void> cancel(Item sale, int units) async {
    if (!await confirm(context,
        'Se anulará toda esa venta (unidades: $units) y volverán al stock.', 'Anular')) {
      return;
    }
    try {
      await db.rpc('void_sale', params: {'p_sale': sale['sale_id']});
      if (mounted) setState(() => data = report());
    } catch (_) {
      if (mounted) say(context, 'No se pudo anular.');
    }
  }

  Widget detail(String product) => FutureBuilder(
      future: db.from('sale_units').select().eq('product_id', product).order('id', ascending: true),
      builder: (_, s) {
        final rows = s.data;
        if (rows == null) return wait(s);
        return Column(children: [
          for (var i = 0; i < rows.length; i++)
            ListTile(
                title: Text('Venta ${i + 1}: ${(rows[i]['day'] as String).split('-').reversed.join('/')}'),
                subtitle: Text('Costo: ${usd(rows[i]['cost'])}\nPrecio: ${usd(rows[i]['price'])}\n'
                    'Ganancia: ${usd(rows[i]['price'] - rows[i]['cost'])}'),
                trailing: TextButton(
                    onPressed: () => cancel(rows[i],
                        rows.where((r) => r['sale_id'] == rows[i]['sale_id']).length),
                    child: const Text('Anular'))),
        ]);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Muebles vendidos')),
      body: FutureBuilder<List<Item>>(
          future: data,
          builder: (_, s) {
            final rows = s.data;
            if (rows == null) return wait(s);
            return ListView(padding: const EdgeInsets.all(12), children: [
              TextField(
                  onChanged: (v) => setState(() => query = v.toLowerCase()),
                  decoration: const InputDecoration(labelText: 'Buscar mueble')),
              for (final e in rows)
                if ((e['name'] as String).toLowerCase().contains(query))
                  Card(
                      key: ValueKey(e['product_id']),
                      color: Colors.white,
                      child: ExpansionTile(
                          title: Text(e['name']),
                          subtitle: Text('Total vendido: ${e['units']}\n'
                              'Ganancia acumulada: ${usd(e['sales'] - e['cost'])}\nVER DETALLE'),
                          children: [detail(e['product_id'])])),
            ]);
          }));
}

class ProfitScreen extends StatefulWidget {
  const ProfitScreen({super.key});
  @override
  State<ProfitScreen> createState() => _ProfitState();
}

class _ProfitState extends State<ProfitScreen> {
  int selected = 0;
  late Future<List<Item>> data = report(today(), today());

  Future<void> choose(int i) async {
    var range = period(i);
    if (i == 4) {
      final r = await showDateRangePicker(
          context: context, firstDate: DateTime(2024), lastDate: DateTime.now());
      if (r == null) return;
      range = (r.start, r.end);
    }
    if (mounted) {
      setState(() {
        selected = i;
        data = report(range.$1, range.$2);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const names = ['Hoy', 'Esta semana', 'Este mes', 'Este año', 'Elegir fechas'];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, children: [
        for (var i = 0; i < 5; i++)
          ChoiceChip(label: Text(names[i]), selected: selected == i, onSelected: (_) => choose(i))
      ]),
      FutureBuilder<List<Item>>(
          future: data,
          builder: (_, s) {
            final r = s.data;
            if (r == null || s.connectionState != ConnectionState.done) return wait(s);
            return Column(children: [
              line('Muebles vendidos', '${total(r, 'units')}'),
              line('Ventas', usd(total(r, 'sales'))),
              line('Costo de vendidos', usd(total(r, 'cost'))),
              line('Ganancia bruta', usd(total(r, 'sales') - total(r, 'cost'))),
            ]);
          }),
    ]);
  }
}
