/**
 * 尼康云创离线演示数据（仅调试包使用）。
 *
 * 模拟器上没有尼康账号也能验收完整界面；数据形状与 NikonCloudService 里
 * 真实 API 的映射结果一致，所以页面代码不需要区分真假数据。
 */
import {
  NikonCamera,
  NikonCameraSlot,
  NikonCloudUser,
  NikonRecipe,
  NikonRecipeBook,
  NikonRecipeSetting
} from '../model/NikonCloudModels';

/** 把演示数据里的「对比度：+15」拆成结构化条目。 */
function setting(text: string): NikonRecipeSetting {
  const index = text.indexOf('：');
  if (index < 0) return { label: text, value: '' };
  return { label: text.substring(0, index), value: text.substring(index + 1) };
}

function recipe(id: string, name: string, creator: string, creatorKind: string,
  description: string, colors: string[], dataStatus: number,
  pictureControlName: string, params: string[], dateText: string): NikonRecipe {
  const settings: NikonRecipeSetting[] = [];
  for (const item of params) {
    settings.push(setting(item));
  }
  return {
    id: id,
    name: name,
    creator: creator,
    creatorKind: creatorKind,
    imageUrl: '',
    description: description,
    outline: description,
    detail: `${name} 是 ${creator} 分享的色彩方案。${description}`,
    memo: '',
    dateText: dateText,
    dataStatus: dataStatus,
    pictureControlName: pictureControlName,
    colors: colors,
    settings: settings,
    colorSettings: [
      { label: '亮部', value: '+5' },
      { label: '阴影', value: '-5' }
    ],
    cameraSettings: [
      { label: '曝光模式', value: 'A' },
      { label: 'ISO 感光度', value: '400' },
      { label: '白平衡', value: '自动' }
    ],
    shootingFields: [
      { label: '机身', value: 'Nikon Z6III' },
      { label: '镜头', value: 'NIKKOR Z 50mm f/1.8 S' },
      { label: '焦距', value: '50mm' },
      { label: '时间', value: '2026-10-18 17:20' },
      { label: '地点', value: '上海' }
    ],
    shortUrl: `https://imagingcloud.nikon.com.cn/recipe/release/detail?id=${id}&recipe_lang=zh-cn`
  };
}

export class NikonCloudMock {
  /** 演示模式下详情已经内嵌在列表数据里，直接返回同一份。 */
  static detail(recipe: NikonRecipe): NikonRecipe {
    return recipe;
  }

  static user(): NikonCloudUser {
    return {
      guid: 'demo-user',
      displayName: '演示账号',
      email: 'demo@nikon.example',
      countryCode: 'CN',
      languageCode: 'zh-cn',
      phone: '',
      demo: true
    };
  }

  static recipes(): NikonRecipe[] {
    return [
      recipe('demo-01', 'Teal & Orange', 'Nikon', 'nikon',
        '加强蓝色与橙色的对比，适合日落、街头与金色时刻的人像。',
        ['#0E7C86', '#F29E4C'], 2, '灵活色彩',
        ['对比度：+15', '饱和度：+20', '色相：青橙'], '2026-10-18'),
      recipe('demo-02', 'Neon Glow', 'Nikon', 'nikon',
        '亮粉中间调与深蓝阴影，带一点复古未来主义的赛博感。',
        ['#FF2E88', '#1B1464'], 2, '灵活色彩',
        ['对比度：+20', '饱和度：+25', '阴影：蓝'], '2026-10-18'),
      recipe('demo-03', 'Cinematic Blue', 'Nikon', 'nikon',
        '高光偏暖、中间调与阴影压向青蓝，像电影画面一样克制。',
        ['#1B3B6F', '#F2C14E'], 2, '灵活色彩',
        ['对比度：0', '饱和度：+10', '高光：暖'], '2026-10-18'),
      recipe('demo-04', 'Vintage Mellow', 'Nikon', 'nikon',
        '微微褪色却仍然饱满的色彩，像翻到一张旧胶片。',
        ['#A47148', '#E8D5B7'], 2, '灵活色彩',
        ['对比度：-10', '饱和度：-5', '颗粒：弱'], '2026-10-18'),
      recipe('demo-05', 'Pastel Nostalgia', 'Nikon', 'nikon',
        '淡黄色薄雾与柔和对比，适合蓝天、黄墙和轻松的旅行照。',
        ['#F7D9AA', '#8EC5C8'], 2, '灵活色彩',
        ['对比度：-15', '饱和度：-10', '高光：柔'], '2026-10-18'),
      recipe('demo-06', 'Golden Dusk', 'Nikon', 'nikon',
        '把画面浸在暖金色里，适合日落、逆光与室内暖灯。',
        ['#D98032', '#FFD166'], 2, '灵活色彩',
        ['对比度：-5', '饱和度：+15', '白平衡：暖'], '2026-10-18'),
      recipe('demo-07', 'Boho Look', 'Nikon', 'nikon',
        '低饱和的粉色与暖阴影，营造柔软、梦幻的生活方式氛围。',
        ['#D8A7B1', '#B5838D'], 2, '灵活色彩',
        ['对比度：-10', '饱和度：-20', '阴影：粉'], '2026-10-18'),
      recipe('demo-08', 'Red Mood', 'Nikon', 'nikon',
        '受香港电影启发的红色中间调，浓烈又带一点怀旧。',
        ['#8B1E3F', '#E76F51'], 2, '灵活色彩',
        ['对比度：+10', '饱和度：+20', '红色：+'], '2026-10-18'),
      recipe('demo-09', 'Purple Mood', 'Nikon', 'nikon',
        '紫色阴影与黄色高光，适合夜景、霓虹和暗调人像。',
        ['#5B2A86', '#F2C14E'], 2, '灵活色彩',
        ['对比度：+15', '饱和度：+10', '阴影：紫'], '2026-10-18'),
      recipe('demo-10', 'Cine Mood', 'Nikon', 'nikon',
        '橙青对撞的经典电影配色，室内外都能用。',
        ['#264653', '#E9C46A'], 2, '灵活色彩',
        ['对比度：0', '饱和度：+15', '阴影：青'], '2026-10-18'),
      recipe('demo-11', 'Blue Mood', 'Nikon', 'nikon',
        '暖色高光配清晰的蓝色阴影，适合晴天和金色时刻。',
        ['#2A6F97', '#F4A261'], 2, '灵活色彩',
        ['对比度：+5', '饱和度：+10', '阴影：蓝'], '2026-10-18'),
      recipe('demo-12', 'Bleach Blue', 'Nikon', 'nikon',
        '高对比、低饱和的蓝绿色调，让自然景观更安静。',
        ['#3A6B7E', '#D9E4E8'], 2, '灵活色彩',
        ['对比度：+20', '饱和度：-15', '高光：冷'], '2026-10-18'),
      recipe('demo-s1', '我的胶片感', '我', 'mine',
        '偏暖的褪色高光与轻微颗粒，日常扫街用得多。',
        ['#8D6E63', '#D7CCC8'], 4, '灵活色彩',
        ['对比度：-5', '饱和度：-10', '高光：暖'], '2026-11-02'),
      recipe('demo-s2', '海边人像', '我', 'mine',
        '压低蓝色饱和度、提亮肤色，阴天海边也不显脏。',
        ['#4F8A8B', '#F6D6AD'], 4, '灵活色彩',
        ['对比度：-10', '饱和度：+5', '肤色：亮'], '2026-11-04'),
      recipe('demo-s3', '夜色霓虹', '我', 'mine',
        '高对比霓虹色，适合雨夜和便利店门口的街拍。',
        ['#7B2CBF', '#FF006E'], 3, '灵活色彩',
        ['对比度：+25', '饱和度：+30', '阴影：紫'], '2026-11-06')
    ];
  }

  static books(): NikonRecipeBook[] {
    return [
      { id: 'demo-book-1', name: '我的色彩方案', publicSetting: 0, count: 3 },
      { id: 'demo-book-2', name: '旅行随拍', publicSetting: 1, count: 2 },
      { id: 'demo-book-3', name: '人像', publicSetting: 0, count: 1 }
    ];
  }

  static bookRecipeIds(bookId: string): string[] {
    if (bookId === 'demo-book-2') return ['demo-06', 'demo-05'];
    if (bookId === 'demo-book-3') return ['demo-s2'];
    // 空字符串代表「全部方案」。
    return ['demo-s1', 'demo-s2', 'demo-s3'];
  }

  static cameras(): NikonCamera[] {
    return [
      {
        deviceId: 'demo-cam-1',
        name: 'Nikon Z6III',
        serialNo: '6100123',
        imageUrl: '',
        connectionState: '1',
        firmwareVersion: '2.10',
        firmwareLatest: '2.10',
        purchaseDate: '2025-03-12',
        registrationDate: '2025-03-13',
        lastConnection: '2026-11-12 08:40',
        recipeIds: ['demo-01', 'demo-02', 'demo-03', 'demo-s1', 'demo-s2'],
        syncStatus: 2,
        syncDate: '2026-11-12 08:40'
      },
      {
        deviceId: 'demo-cam-2',
        name: 'Nikon Zf',
        serialNo: '7200456',
        imageUrl: '',
        connectionState: '0',
        firmwareVersion: '1.20',
        firmwareLatest: '1.30',
        purchaseDate: '2024-09-01',
        registrationDate: '2024-09-02',
        lastConnection: '2026-11-08 21:15',
        recipeIds: ['demo-06', 'demo-07', 'demo-s3'],
        syncStatus: 0,
        syncDate: ''
      }
    ];
  }

  static slots(camera: NikonCamera, all: NikonRecipe[]): NikonCameraSlot[] {
    const result: NikonCameraSlot[] = [];
    for (let i = 0; i < 9; i++) {
      const recipeId = camera.recipeIds[i];
      let found: NikonRecipe | null = null;
      for (const item of all) {
        if (item.id === recipeId) {
          found = item;
          break;
        }
      }
      result.push({ index: i, recipe: found });
    }
    return result;
  }
}
