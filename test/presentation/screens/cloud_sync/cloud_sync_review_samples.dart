import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';

const _differs = CloudSyncUnreadableValue();

CloudSyncItemChange reviewItem(
  String id, {
  CloudSyncItemCategory category = CloudSyncItemCategory.fixedTags,
  CloudSyncItemType type = CloudSyncItemType.fixedTag,
  CloudSyncItemChangeKind kind = CloudSyncItemChangeKind.modified,
  CloudSyncChangeOrigin origin = CloudSyncChangeOrigin.cloud,
  String? title,
  List<CloudSyncItemDetail> details = const [],
  Set<String> requires = const {},
}) => CloudSyncItemChange(
  id: id,
  category: category,
  type: type,
  kind: kind,
  origin: origin,
  title: title ?? id,
  details: details,
  requires: requires,
);

/// One item of every kind and origin, with short, long and unreadable parts.
final reviewSamples = <CloudSyncItemChange>[
  reviewItem(
    'light',
    title: '柔光氛围',
    details: const [
      CloudSyncItemDetail(
        CloudSyncDetailField.content,
        local: 'soft lighting, volumetric light, lens flare, blurry background',
        remote:
            'soft lighting, rim light, volumetric light, depth of field, '
            'blurry background',
      ),
      CloudSyncItemDetail(CloudSyncDetailField.weight, local: 1.0, remote: 1.2),
    ],
  ),
  reviewItem(
    'quality',
    title: '画质',
    origin: CloudSyncChangeOrigin.both,
    details: const [
      CloudSyncItemDetail(
        CloudSyncDetailField.content,
        local: 'masterpiece, best quality, very aesthetic',
        remote: 'masterpiece, best quality, absurdres, no text',
      ),
      CloudSyncItemDetail(
        CloudSyncDetailField.enabled,
        local: true,
        remote: false,
      ),
      CloudSyncItemDetail(
        CloudSyncDetailField.position,
        local: 'suffix',
        remote: 'prefix',
      ),
    ],
  ),
  reviewItem(
    'gone',
    title: '旧的构图词',
    kind: CloudSyncItemChangeKind.deleted,
    details: const [
      CloudSyncItemDetail(
        CloudSyncDetailField.content,
        local: 'dutch angle, from below',
      ),
    ],
  ),
  reviewItem(
    'link',
    title: '画质 ↔ 低质量',
    type: CloudSyncItemType.fixedTagLink,
    kind: CloudSyncItemChangeKind.added,
  ),
  reviewItem(
    'folder',
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.tagCategory,
    kind: CloudSyncItemChangeKind.added,
    title: '服装',
  ),
  reviewItem(
    'dress',
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.tagEntry,
    kind: CloudSyncItemChangeKind.added,
    title: '白色连衣裙',
    details: const [
      CloudSyncItemDetail(
        CloudSyncDetailField.content,
        remote: 'white dress, sleeveless, frilled hem',
      ),
      CloudSyncItemDetail(CloudSyncDetailField.preview, remote: _differs),
    ],
    requires: const {'folder'},
  ),
  reviewItem(
    'sky',
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.tagEntry,
    origin: CloudSyncChangeOrigin.local,
    title: '一个名字特别长、长到在手机上怎么都放不进一行里去的天空与云层词条',
    details: const [
      CloudSyncItemDetail(
        CloudSyncDetailField.preview,
        local: _differs,
        remote: _differs,
      ),
      CloudSyncItemDetail(CloudSyncDetailField.category, remote: '自然'),
    ],
  ),
  reviewItem(
    'mine',
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.tagEntry,
    kind: CloudSyncItemChangeKind.deleted,
    origin: CloudSyncChangeOrigin.local,
    title: '还没推送的新词条',
  ),
  reviewItem(
    'back',
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.tagEntry,
    kind: CloudSyncItemChangeKind.added,
    origin: CloudSyncChangeOrigin.local,
    title: '本机删掉的词条',
  ),
  const CloudSyncItemChange(
    id: 'order',
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.order,
    kind: CloudSyncItemChangeKind.modified,
    origin: CloudSyncChangeOrigin.cloud,
  ),
  const CloudSyncItemChange(
    id: 'autocomplete',
    category: CloudSyncItemCategory.settings,
    type: CloudSyncItemType.autocomplete,
    kind: CloudSyncItemChangeKind.modified,
    origin: CloudSyncChangeOrigin.unknown,
    details: [
      CloudSyncItemDetail(
        CloudSyncDetailField.setting,
        settingKey: StorageKeys.autocompleteResultLimit,
        local: 20,
        remote: 50,
      ),
      CloudSyncItemDetail(
        CloudSyncDetailField.setting,
        settingKey: StorageKeys.autocompleteShowAliases,
        local: true,
        remote: false,
      ),
    ],
  ),
  const CloudSyncItemChange(
    id: 'watermark',
    category: CloudSyncItemCategory.settings,
    type: CloudSyncItemType.watermark,
    kind: CloudSyncItemChangeKind.modified,
    origin: CloudSyncChangeOrigin.cloud,
    details: [
      CloudSyncItemDetail(
        CloudSyncDetailField.setting,
        settingKey: StorageKeys.watermarkConfigV1,
        local: _differs,
        remote: _differs,
      ),
    ],
  ),
];
