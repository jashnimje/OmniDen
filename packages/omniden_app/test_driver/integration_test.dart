// Runs an integration test under `flutter drive`, for the profile-mode
// timings of `integration_test/workbench_perf_test.dart`, and writes what
// the test reports to build/integration_response_data.json.
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
