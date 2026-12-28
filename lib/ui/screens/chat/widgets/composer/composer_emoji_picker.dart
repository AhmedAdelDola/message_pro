import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../../core/constants/app_colors.dart';

class _EmojiCategory {
  final IconData? iconData;
  final String? emojiIcon;
  final String labelEn;
  final String labelAr;
  final List<_EmojiEntry> emojis;

  const _EmojiCategory({
    this.iconData,
    this.emojiIcon,
    required this.labelEn,
    required this.labelAr,
    required this.emojis,
  });
}

class _EmojiEntry {
  final String emoji;
  final String keywords;

  const _EmojiEntry(this.emoji, this.keywords);
}

/// Inline WhatsApp-style emoji picker docked below the chat composer.
class ComposerEmojiPicker extends StatefulWidget {
  final ValueChanged<String> onSelectEmoji;
  final VoidCallback onBackspace;

  const ComposerEmojiPicker({
    super.key,
    required this.onSelectEmoji,
    required this.onBackspace,
  });

  @override
  State<ComposerEmojiPicker> createState() => _ComposerEmojiPickerState();
}

class _ComposerEmojiPickerState extends State<ComposerEmojiPicker>
    with WidgetsBindingObserver {
  static const String _recentPrefsKey = 'composer_recent_emojis_v1';
  static const int _maxRecentCount = 24;

  int _selectedCategoryIndex = 1; // Default to Smileys; switches to 0 if recents exist
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  List<String> _recentEmojis = [];

  static const List<_EmojiCategory> _staticCategories = [
    _EmojiCategory(
      emojiIcon: '😊',
      labelEn: 'Smileys & People',
      labelAr: 'الوجوه والتعبيرات',
      emojis: [
        _EmojiEntry('😀', 'grin happy smile'),
        _EmojiEntry('😃', 'smile happy joy'),
        _EmojiEntry('😄', 'laugh happy smile'),
        _EmojiEntry('😁', 'grin teeth happy'),
        _EmojiEntry('😆', 'laugh haha'),
        _EmojiEntry('😅', 'sweat nervous laugh'),
        _EmojiEntry('😂', 'tears joy laugh lol'),
        _EmojiEntry('🤣', 'rofl laugh'),
        _EmojiEntry('😊', 'blush smile warm'),
        _EmojiEntry('😇', 'angel innocent'),
        _EmojiEntry('🙂', 'slight smile'),
        _EmojiEntry('🙃', 'upside down'),
        _EmojiEntry('😉', 'wink'),
        _EmojiEntry('😌', 'relieved calm'),
        _EmojiEntry('😍', 'love heart eyes'),
        _EmojiEntry('🥰', 'love hearts adore'),
        _EmojiEntry('😘', 'kiss love'),
        _EmojiEntry('😋', 'yum delicious'),
        _EmojiEntry('😜', 'wink tongue'),
        _EmojiEntry('😎', 'cool sunglasses'),
        _EmojiEntry('🤩', 'star eyes excited'),
        _EmojiEntry('🥳', 'party celebrate'),
        _EmojiEntry('😏', 'smirk'),
        _EmojiEntry('🤔', 'think thinking'),
        _EmojiEntry('🤗', 'hug'),
        _EmojiEntry('🫡', 'salute'),
        _EmojiEntry('😐', 'neutral'),
        _EmojiEntry('😑', 'expressionless'),
        _EmojiEntry('🙄', 'eyeroll'),
        _EmojiEntry('😮', 'surprised wow'),
        _EmojiEntry('🥺', 'pleading puppy'),
        _EmojiEntry('😢', 'cry sad tear'),
        _EmojiEntry('😭', 'sob cry sad'),
        _EmojiEntry('😤', 'angry huff'),
        _EmojiEntry('😡', 'angry mad'),
        _EmojiEntry('😴', 'sleep tired'),
        _EmojiEntry('🤒', 'sick fever'),
        _EmojiEntry('👋', 'wave hello hi bye'),
        _EmojiEntry('🤚', 'hand raised'),
        _EmojiEntry('👌', 'ok perfect'),
        _EmojiEntry('✌️', 'peace victory'),
        _EmojiEntry('🤞', 'fingers crossed luck'),
        _EmojiEntry('👍', 'thumbs up yes good like'),
        _EmojiEntry('👎', 'thumbs down no bad'),
        _EmojiEntry('👏', 'clap applause bravo'),
        _EmojiEntry('🙌', 'celebrate praise'),
        _EmojiEntry('🤝', 'handshake deal agree'),
        _EmojiEntry('🙏', 'pray please thanks'),
        _EmojiEntry('💪', 'strong muscle power'),
        _EmojiEntry('🫶', 'heart hands love'),
      ],
    ),
    _EmojiCategory(
      emojiIcon: '🐻',
      labelEn: 'Animals & Nature',
      labelAr: 'الطبيعة والحيوانات',
      emojis: [
        _EmojiEntry('🐶', 'dog puppy'),
        _EmojiEntry('🐱', 'cat kitty'),
        _EmojiEntry('🦁', 'lion'),
        _EmojiEntry('🐻', 'bear'),
        _EmojiEntry('🐼', 'panda'),
        _EmojiEntry('🦋', 'butterfly'),
        _EmojiEntry('🌹', 'rose flower'),
        _EmojiEntry('🌸', 'blossom flower'),
        _EmojiEntry('🌺', 'hibiscus flower'),
        _EmojiEntry('🌻', 'sunflower'),
        _EmojiEntry('💐', 'bouquet flowers'),
        _EmojiEntry('🌿', 'leaf plant'),
        _EmojiEntry('🌴', 'palm tree'),
        _EmojiEntry('☀️', 'sun sunny'),
        _EmojiEntry('🌤️', 'partly sunny'),
        _EmojiEntry('🌙', 'moon night'),
        _EmojiEntry('⭐', 'star'),
        _EmojiEntry('🌟', 'glowing star'),
        _EmojiEntry('🌈', 'rainbow'),
        _EmojiEntry('🔥', 'fire hot lit'),
        _EmojiEntry('💧', 'water drop'),
        _EmojiEntry('❄️', 'snow cold'),
        _EmojiEntry('⚡', 'zap lightning fast'),
        _EmojiEntry('✨', 'sparkles magic'),
      ],
    ),
    _EmojiCategory(
      emojiIcon: '🍔',
      labelEn: 'Food & Drink',
      labelAr: 'الطعام والشراب',
      emojis: [
        _EmojiEntry('☕', 'coffee tea hot'),
        _EmojiEntry('🍵', 'tea green'),
        _EmojiEntry('🥤', 'drink cup soda'),
        _EmojiEntry('🧃', 'juice box'),
        _EmojiEntry('🍕', 'pizza'),
        _EmojiEntry('🍔', 'burger'),
        _EmojiEntry('🍟', 'fries'),
        _EmojiEntry('🍗', 'chicken'),
        _EmojiEntry('🥗', 'salad'),
        _EmojiEntry('🍰', 'cake'),
        _EmojiEntry('🎂', 'birthday cake'),
        _EmojiEntry('🍫', 'chocolate'),
        _EmojiEntry('🍩', 'donut'),
        _EmojiEntry('🍎', 'apple'),
        _EmojiEntry('🍓', 'strawberry'),
        _EmojiEntry('🍇', 'grapes'),
      ],
    ),
    _EmojiCategory(
      emojiIcon: '⚽',
      labelEn: 'Celebration & Activities',
      labelAr: 'الاحتفالات والأنشطة',
      emojis: [
        _EmojiEntry('🎉', 'party confetti celebrate'),
        _EmojiEntry('🎊', 'confetti ball'),
        _EmojiEntry('🎁', 'gift present'),
        _EmojiEntry('🎈', 'balloon'),
        _EmojiEntry('🏆', 'trophy win'),
        _EmojiEntry('🥇', 'gold first medal'),
        _EmojiEntry('🎯', 'target goal bullseye'),
        _EmojiEntry('⚽', 'soccer football'),
        _EmojiEntry('🏀', 'basketball'),
        _EmojiEntry('🎮', 'game controller'),
        _EmojiEntry('🎵', 'music note'),
        _EmojiEntry('🎶', 'music notes'),
        _EmojiEntry('🎬', 'movie film'),
        _EmojiEntry('📸', 'camera photo'),
        _EmojiEntry('🎨', 'art paint'),
        _EmojiEntry('📚', 'books study'),
      ],
    ),
    _EmojiCategory(
      emojiIcon: '✈️',
      labelEn: 'Travel & Places',
      labelAr: 'السفر والأماكن',
      emojis: [
        _EmojiEntry('🚗', 'car drive'),
        _EmojiEntry('🚕', 'taxi'),
        _EmojiEntry('🚚', 'truck shipping delivery'),
        _EmojiEntry('✈️', 'plane flight travel'),
        _EmojiEntry('🚀', 'rocket launch fast'),
        _EmojiEntry('🏠', 'house home'),
        _EmojiEntry('🏢', 'office building'),
        _EmojiEntry('🏪', 'store shop'),
        _EmojiEntry('🕌', 'mosque'),
        _EmojiEntry('📍', 'location pin map'),
        _EmojiEntry('🗺️', 'map'),
        _EmojiEntry('🌍', 'earth world globe'),
      ],
    ),
    _EmojiCategory(
      emojiIcon: '💡',
      labelEn: 'Objects & Work',
      labelAr: 'الأدوات والعمل',
      emojis: [
        _EmojiEntry('📞', 'phone call'),
        _EmojiEntry('📱', 'mobile phone'),
        _EmojiEntry('💻', 'laptop computer'),
        _EmojiEntry('💬', 'chat message'),
        _EmojiEntry('📧', 'email mail'),
        _EmojiEntry('📩', 'envelope message'),
        _EmojiEntry('📅', 'calendar date schedule'),
        _EmojiEntry('⏰', 'clock alarm time'),
        _EmojiEntry('⏳', 'hourglass wait'),
        _EmojiEntry('💼', 'briefcase work business'),
        _EmojiEntry('📦', 'package box order delivery'),
        _EmojiEntry('💳', 'card payment'),
        _EmojiEntry('💰', 'money bag price'),
        _EmojiEntry('💵', 'dollar cash'),
        _EmojiEntry('🧾', 'receipt invoice'),
        _EmojiEntry('📝', 'memo note write'),
        _EmojiEntry('📌', 'pin'),
        _EmojiEntry('📎', 'paperclip attach'),
        _EmojiEntry('🔗', 'link url'),
        _EmojiEntry('🔒', 'lock security'),
        _EmojiEntry('🔑', 'key'),
        _EmojiEntry('💡', 'idea light bulb'),
        _EmojiEntry('🔔', 'bell notification'),
        _EmojiEntry('🤖', 'bot ai robot'),
      ],
    ),
    _EmojiCategory(
      emojiIcon: '❤️',
      labelEn: 'Hearts & Symbols',
      labelAr: 'القلوب والرموز',
      emojis: [
        _EmojiEntry('❤️', 'red heart love'),
        _EmojiEntry('🧡', 'orange heart'),
        _EmojiEntry('💛', 'yellow heart'),
        _EmojiEntry('💚', 'green heart'),
        _EmojiEntry('💙', 'blue heart'),
        _EmojiEntry('💜', 'purple heart'),
        _EmojiEntry('🤍', 'white heart'),
        _EmojiEntry('🖤', 'black heart'),
        _EmojiEntry('💖', 'sparkling heart'),
        _EmojiEntry('💗', 'growing heart'),
        _EmojiEntry('💕', 'two hearts'),
        _EmojiEntry('💔', 'broken heart'),
        _EmojiEntry('💯', '100 hundred perfect'),
        _EmojiEntry('✅', 'check done yes'),
        _EmojiEntry('☑️', 'checkbox checked'),
        _EmojiEntry('❌', 'cross no cancel'),
        _EmojiEntry('⚠️', 'warning alert'),
        _EmojiEntry('ℹ️', 'info information'),
        _EmojiEntry('❓', 'question'),
        _EmojiEntry('❗', 'exclamation'),
        _EmojiEntry('➡️', 'arrow right'),
        _EmojiEntry('⬅️', 'arrow left'),
        _EmojiEntry('⬆️', 'arrow up'),
        _EmojiEntry('⬇️', 'arrow down'),
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadRecentEmojis();
  }

  @override
  void didChangeMetrics() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadRecentEmojis() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_recentPrefsKey);
      if (saved != null && saved.isNotEmpty && mounted) {
        setState(() {
          _recentEmojis = saved;
          _selectedCategoryIndex = 0;
        });
      }
    } catch (_) {}
  }

  Future<void> _recordRecentEmoji(String emoji) async {
    final updated = [
      emoji,
      ..._recentEmojis.where((e) => e != emoji),
    ].take(_maxRecentCount).toList();
    setState(() => _recentEmojis = updated);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentPrefsKey, updated);
    } catch (_) {}
  }

  List<_EmojiCategory> get _allCategories => [
        _EmojiCategory(
          iconData: Icons.access_time_rounded,
          labelEn: 'Recent',
          labelAr: 'المستخدمة مؤخراً',
          emojis: _recentEmojis.map((e) => _EmojiEntry(e, 'recent')).toList(),
        ),
        ..._staticCategories,
      ];

  List<_EmojiEntry> get _displayedEmojis {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) {
      return _allCategories[_selectedCategoryIndex].emojis;
    }
    final results = <_EmojiEntry>[];
    final seen = <String>{};
    for (final cat in _staticCategories) {
      for (final item in cat.emojis) {
        if ((item.keywords.contains(q) || item.emoji == q) &&
            seen.add(item.emoji)) {
          results.add(item);
        }
      }
    }
    return results;
  }

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    final rawKeyboardHeight = view.viewInsets.bottom / view.devicePixelRatio;
    if (rawKeyboardHeight > 20) {
      return const SizedBox.shrink();
    }
    final mq = MediaQuery.of(context);
    final pickerHeight = (mq.size.height * 0.33).clamp(220.0, 270.0);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bgColor = isDark ? const Color(0xFF14161A) : const Color(0xFFF3F4F6);
    final barColor = isDark ? const Color(0xFF1C1F24) : Colors.white;
    final surfaceColor = isDark ? const Color(0xFF252830) : const Color(0xFFE9ECF2);
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark ? AppColors.textLightPrimary : AppColors.textDarkPrimary;
    final textSecondary = isDark ? AppColors.textLightSecondary : AppColors.textDarkSecondary;

    final categories = _allCategories;
    final emojis = _displayedEmojis;
    final activeCategory = categories[_selectedCategoryIndex];

    return Container(
      height: pickerHeight,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(top: BorderSide(color: borderColor, width: 0.8)),
      ),
      child: Column(
        children: [
          // Top category tabs or search bar
          if (_isSearching)
            Container(
              color: barColor,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: TextField(
                controller: _searchController,
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                autofocus: true,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: TextStyle(fontSize: 13.5, color: textPrimary),
                decoration: InputDecoration(
                  hintText: isArabic ? 'ابحث عن إيموجي...' : 'Search emoji...',
                  hintStyle: TextStyle(fontSize: 12.5, color: textSecondary),
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: textSecondary),
                  suffixIcon: IconButton(
                    icon: Icon(Icons.close_rounded, size: 18, color: textSecondary),
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                        _isSearching = false;
                      });
                    },
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: surfaceColor,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            )
          else
            Container(
              color: barColor,
              height: 40,
              child: Row(
                children: List.generate(categories.length, (idx) {
                  final cat = categories[idx];
                  final isSelected = idx == _selectedCategoryIndex;
                  return Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _selectedCategoryIndex = idx),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: isSelected ? AppColors.primary : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                        ),
                        child: cat.iconData != null
                            ? Icon(
                                cat.iconData,
                                size: 19,
                                color: isSelected ? AppColors.primary : textSecondary,
                              )
                            : Opacity(
                                opacity: isSelected ? 1.0 : 0.65,
                                child: Text(
                                  cat.emojiIcon ?? '',
                                  style: const TextStyle(fontSize: 17),
                                ),
                              ),
                      ),
                    ),
                  );
                }),
              ),
            ),

          // Category label (when not searching)
          if (!_isSearching)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
              child: Text(
                isArabic ? activeCategory.labelAr : activeCategory.labelEn,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
              ),
            ),

          // Emoji grid
          Expanded(
            child: emojis.isEmpty
                ? Center(
                    child: Text(
                      _isSearching
                          ? (isArabic ? 'لا توجد نتائج' : 'No emojis found')
                          : (isArabic
                              ? 'لا توجد إيموجي مستخدمة مؤخراً'
                              : 'No recent emojis yet'),
                      style: TextStyle(fontSize: 12.5, color: textSecondary),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 8,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                    ),
                    itemCount: emojis.length,
                    itemBuilder: (context, index) {
                      final item = emojis[index];
                      return InkWell(
                        onTap: () {
                          widget.onSelectEmoji(item.emoji);
                          _recordRecentEmoji(item.emoji);
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Center(
                          child: Text(
                            item.emoji,
                            style: const TextStyle(fontSize: 25),
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Bottom action bar (Search & Backspace, like WhatsApp)
          Container(
            height: 40,
            color: barColor,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                    _isSearching ? Icons.emoji_emotions_outlined : Icons.search_rounded,
                    size: 20,
                    color: _isSearching ? AppColors.primary : textSecondary,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: isArabic ? 'بحث' : 'Search',
                  onPressed: () {
                    setState(() {
                      _isSearching = !_isSearching;
                      if (!_isSearching) {
                        _searchController.clear();
                        _searchQuery = '';
                      }
                    });
                  },
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    Icons.backspace_outlined,
                    size: 20,
                    color: textSecondary,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: isArabic ? 'حذف' : 'Backspace',
                  onPressed: widget.onBackspace,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
