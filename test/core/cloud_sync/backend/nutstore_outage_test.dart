import 'fake_cloud_providers.dart';
import 'transfer_outage_contract.dart';
import 'upload_outage_contract.dart';

void main() {
  runUploadOutageContract(fakeNutstore);
  runTransferOutageContract(fakeNutstore);
}
