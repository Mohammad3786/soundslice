import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'state/studio_controller.dart';
import 'theme/studio_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SoundSliceApp());
}

class SoundSliceApp extends StatefulWidget {
  const SoundSliceApp({
    super.key,
    this.controller,
  });

  final StudioController? controller;

  @override
  State<SoundSliceApp> createState() => _SoundSliceAppState();
}

class _SoundSliceAppState extends State<SoundSliceApp> {
  late final StudioController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? StudioController();
    _controller.initialize();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SoundSlice',
      debugShowCheckedModeBanner: false,
      theme: buildStudioTheme(),
      home: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          if (!_controller.isInitialized) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }
          return HomeScreen(controller: _controller);
        },
      ),
    );
  }
}
