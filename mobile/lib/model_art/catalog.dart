part of 'model_art.dart';

const _assetDirectory = 'assets/models/';
const _defaultRobotAsset = 'default-robot.webp';
String get _defaultRobotName => MobileCopy.standInTerminal.current;
String get _defaultRobotDescription => MobileCopy.standInDescription.current;
String get _defaultRobotProfile => MobileCopy.standInProfile.current;
String get _defaultRobotTrivia => MobileCopy.standInTrivia.current;

enum _WorkFormat { standing, avatar }

class _ModelWork {
  factory _ModelWork.fromJson(Map<String, dynamic> source, Locale locale) {
    final translated = (source['localized'] as Map?)?[locale.languageCode] as Map?;
    return _ModelWork._(source, locale.languageCode, {
      ...source,
      if (translated != null) ...Map<String, dynamic>.from(translated),
      'name': cloverModelFamilyName(source['id'] as String, locale) ?? source['name'],
    });
  }

  final Map<String, dynamic> _source;
  final String _language;
  _ModelWork inLocale(Locale locale) => _language == locale.languageCode
      ? this : _ModelWork.fromJson(_source, locale);

  _ModelWork._(this._source, this._language, Map<String, dynamic> data)
      : id = data['id'] as String,
        name = data['name'] as String,
        profile = data['profile'] as String,
        trivia = data['trivia'] as String,
        description = data['description'] as String,
        format = switch (data['format']) {
          'standing' => _WorkFormat.standing,
          'avatar-only' => _WorkFormat.avatar,
          _ =>
            throw FormatException('Unknown artwork format: ${data['format']}'),
        },
        author = data['author'] as String,
        usage = data['usage'] as String,
        asset = data['asset'] as String,
        avatarAsset = data['avatarAsset'] as String?,
        galleryAsset = (data['galleryAsset'] ?? data['asset']) as String,
        _galleryPaperTone = (data['galleryPaperTone'] as int?) ?? 255,
        galleryBorderInset = (data['galleryBorderInset'] as int?) ?? 0,
        galleryWidth =
            (data['galleryAssetWidth'] ?? data['assetWidth']) as int?,
        galleryHeight =
            (data['galleryAssetHeight'] ?? data['assetHeight']) as int?,
        galleryDescription =
            (data['galleryDescription'] ?? data['description']) as String,
        galleryAuthor = (data['galleryAuthor'] ?? data['author']) as String,
        galleryUsage = (data['galleryUsage'] ?? data['usage']) as String,
        gallerySource = _uri(data['gallerySource'] ?? data['source']),
        galleryNotice = _uri(data['galleryNotice'] ?? data['notice']),
        galleryAvatarCrop = data['galleryAvatarCrop'] == null
            ? null
            : _AvatarCrop.fromJson(data['galleryAvatarCrop'] as List<dynamic>),
        toolPortraitAsset = data['toolPortraitAsset'] as String?,
        toolIdleAsset = data['toolIdleAsset'] as String?,
        source = _uri(data['source']),
        notice = _uri(data['notice']),
        triviaSource = _optionalUri(data['triviaSource']),
        avatarSource = _optionalUri(data['avatarSource']),
        license = _optionalUri(data['license']),
        originalDesigner = _optionalUri(data['originalDesigner']),
        avatarCrop = data['avatarCrop'] == null
            ? null
            : _AvatarCrop.fromJson(data['avatarCrop'] as List<dynamic>);

  final String id;
  final String name;
  final String profile;
  final String trivia;
  final String description;
  final _WorkFormat format;
  final String author;
  final String usage;
  final String asset;
  final String? avatarAsset;
  final String galleryAsset;
  final int _galleryPaperTone, galleryBorderInset;
  final int? galleryWidth, galleryHeight;
  Color get galleryPaper => Color.fromARGB(
      255, _galleryPaperTone, _galleryPaperTone, _galleryPaperTone);
  final String galleryDescription;
  final String galleryAuthor;
  final String galleryUsage;
  final Uri gallerySource;
  final Uri galleryNotice;
  final _AvatarCrop? galleryAvatarCrop;
  final String? toolPortraitAsset;
  final String? toolIdleAsset;
  final Uri source;
  final Uri notice;
  final Uri? triviaSource;
  final Uri? avatarSource;
  final Uri? license;
  final Uri? originalDesigner;
  final _AvatarCrop? avatarCrop;

  static Uri _uri(Object? value) {
    final uri = Uri.parse(value as String);
    if (uri.scheme != 'https' || uri.host.isEmpty) {
      throw FormatException('Expected an HTTPS artwork URL', value);
    }
    return uri;
  }

  static Uri? _optionalUri(Object? value) => value == null ? null : _uri(value);
}

class _AvatarCrop {
  _AvatarCrop.fromJson(List<dynamic> values)
      : centerX = (values[0] as num).toDouble(),
        centerY = (values[1] as num).toDouble(),
        heightToWidth = (values[2] as num).toDouble(),
        widthFraction =
            values.length > 3 ? (values[3] as num).toDouble() : 1 / 2.2;

  final double centerX;
  final double centerY;
  final double heightToWidth;
  final double widthFraction;
}

String? _reportedFamily(String? family) =>
    family == null || family.trim().isEmpty ? null : family;

class _Collection {
  _Collection(List<_ModelWork> works)
      : groups = [
          works.take(6).toList(),
          works.skip(6).take(6).toList(),
          works.skip(12).toList(),
        ],
        _worksById = {
          for (final work in works) work.id: work,
          for (final work in works) work.name.toLowerCase(): work,
        };

  final List<List<_ModelWork>> groups;
  final Map<String, _ModelWork> _worksById;

  _ModelWork? byFamily(String? family) =>
      _worksById[family?.trim().toLowerCase()];

  final _localized = <String, _Collection>{};

  _Collection inLocale(Locale locale) {
    if (locale.languageCode == 'zh') return this;
    return _localized.putIfAbsent(locale.languageCode, () => _Collection([
      for (final group in groups)
        for (final work in group) work.inLocale(locale),
    ]));
  }

  static final _loads = Expando<Future<_Collection>>();
  static Future<_Collection> load(AssetBundle bundle) =>
      _loads[bundle] ??= _readBundle(bundle);

  static Future<_Collection> _readBundle(AssetBundle bundle) async {
    try {
      final manifest = await bundle.loadString(
        '${_assetDirectory}model-art.json',
      );
      final data = jsonDecode(manifest) as Map<String, dynamic>;
      final models = (data['models'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map((work) => _ModelWork.fromJson(work, const Locale('zh', 'CN')))
          .toList();
      if (models.length < 13)
        throw const FormatException('Incomplete collection');
      return _Collection(models);
    } catch (_) {
      _loads[bundle] = null;
      rethrow;
    }
  }
}

class _WithCollection extends StatelessWidget {
  const _WithCollection({
    required this.loading,
    required this.error,
    required this.builder,
  });

  final Widget loading;
  final Widget error;
  final Widget Function(BuildContext, _Collection) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<_Collection>(
        future: _Collection.load(DefaultAssetBundle.of(context)),
        builder: (context, snapshot) {
          if (snapshot.hasData) return builder(context, snapshot.requireData.inLocale(Localizations.localeOf(context)));
          return snapshot.hasError ? error : loading;
        },
      );
}

class _CollectionLoading extends StatelessWidget {
  const _CollectionLoading();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: Text(MobileCopy.loadingCharacterInformation.of(context))),
      );
}

class _CollectionError extends StatelessWidget {
  const _CollectionError(this.name);

  final String? name;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text([if (name != null) name!, MobileCopy.characterInformationUnavailable.of(context)].join(' · ')),
      );
}
