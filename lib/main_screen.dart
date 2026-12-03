import 'package:billin/beranda/beranda_page.dart';
import 'package:billin/common/c_colors.dart';
import 'package:billin/hasil_scan/hasil_scan.dart';
import 'package:billin/model/receipt.dart';
import 'package:billin/profile/profile_page.dart';
import 'package:billin/scan/scan_flow.dart';
import 'package:flutter/material.dart';
import 'package:billin/common/navbar.dart';
import 'package:billin/scan/scan_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  bool skipScan = false;

  final List<Widget> _pages = const [
    BerandaPage(),
    ProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    getPrefs();
  }
  
  Future getPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final getPrefs = prefs.getBool('skipScan');
    if (getPrefs != null) {
      skipScan = getPrefs;
    }
  }
  
  void _openScanner() async {
    await getPrefs();

    if (!mounted) return;
    skipScan ? Navigator.push(context, MaterialPageRoute(builder: (context) => HasilScan(receipt: ReceiptData.edge())) ) : openReceiptScanner(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CColors.background,
      body: IndexedStack(index: _currentIndex, children: _pages),
      bottomNavigationBar: Navbar(
        currentIndex: _currentIndex,
        onTap: (i) => setState(() => _currentIndex = i),
        onScanTap: _openScanner,
      ),
    );
  }
}

// Future setPrefs() async {
//   final prefs = await SharedPreferences.getInstance();
//   await prefs.setBool('skipScan', true);
// }

