import 'fake_cloud_providers.dart';
import 'github_fake_api.dart';
import 'transfer_outage_contract.dart';
import 'upload_outage_contract.dart';

void main() {
  runUploadOutageContract(fakeGitHub);
  runTransferOutageContract(
    fakeGitHub,
    openUntouched: () =>
        FakeGitHubApi(emptyRepository: true, defaultBranch: 'main'),
  );
}
