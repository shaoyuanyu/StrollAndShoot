import { describe, it, expect } from '@ohos/hypium';
import {
  defaultRecipeQuery,
  hasActiveFilter,
  pictureControlOptions,
  queryRecipes
} from '../main/ets/utils/NikonRecipeQuery';
import type { NikonRecipeQuery } from '../main/ets/utils/NikonRecipeQuery';
import type { NikonRecipe } from '../main/ets/model/NikonCloudModels';

function recipe(id: string, name: string, creator: string, creatorKind: string,
  description: string, pictureControl: string, dateText: string): NikonRecipe {
  return {
    id: id,
    name: name,
    creator: creator,
    creatorKind: creatorKind,
    imageUrl: '',
    description: description,
    outline: '',
    detail: '',
    memo: '',
    dateText: dateText,
    dataStatus: 2,
    pictureControlName: pictureControl,
    colors: [],
    settings: [],
    colorSettings: [],
    cameraSettings: [],
    shootingFields: [],
    shortUrl: ''
  };
}

function sample(): NikonRecipe[] {
  return [
    recipe('1', 'Teal & Orange', 'Nikon', 'nikon', '日落街头', '灵活颜色', '2026-10-01'),
    recipe('2', '蓝调夜景', 'Nikon', 'nikon', '霓虹与雨夜', '灵活颜色', '2026-10-05'),
    recipe('3', 'Soft Portrait', 'Alice', 'other', '柔和肤色', '人像', '2026-09-20'),
    recipe('4', '我的胶片', '我', 'mine', '褪色高光', '单色', '')
  ];
}

function withText(text: string): NikonRecipeQuery {
  const query = defaultRecipeQuery();
  query.text = text;
  return query;
}

export default function nikonRecipeQueryTest() {
  describe('NikonRecipeQuery', () => {
    it('默认查询不过滤也不排序', 0, () => {
      const query = defaultRecipeQuery();
      expect(hasActiveFilter(query)).assertFalse();
      expect(queryRecipes(sample(), query).length).assertEqual(4);
    });

    it('搜索词匹配名称、作者与简介，忽略大小写', 0, () => {
      expect(queryRecipes(sample(), withText('teal')).length).assertEqual(1);
      expect(queryRecipes(sample(), withText('ALICE')).length).assertEqual(1);
      expect(queryRecipes(sample(), withText('霓虹')).length).assertEqual(1);
      expect(queryRecipes(sample(), withText('不存在')).length).assertEqual(0);
    });

    it('搜索词两端空白会被忽略', 0, () => {
      expect(queryRecipes(sample(), withText('  蓝调  ')).length).assertEqual(1);
      expect(hasActiveFilter(withText('   '))).assertFalse();
    });

    it('按作者类型筛选', 0, () => {
      const query = defaultRecipeQuery();
      query.creatorKind = 'nikon';
      expect(queryRecipes(sample(), query).length).assertEqual(2);
      query.creatorKind = 'mine';
      const mine = queryRecipes(sample(), query);
      expect(mine.length).assertEqual(1);
      expect(mine[0].name).assertEqual('我的胶片');
    });

    it('按优化校准筛选，并与搜索词叠加', 0, () => {
      const query = defaultRecipeQuery();
      query.pictureControl = '灵活颜色';
      expect(queryRecipes(sample(), query).length).assertEqual(2);
      query.text = '夜景';
      expect(queryRecipes(sample(), query).length).assertEqual(1);
      expect(hasActiveFilter(query)).assertTrue();
    });

    it('按名称排序，不改动原数组', 0, () => {
      const list = sample();
      const query = defaultRecipeQuery();
      query.sortMode = 1;
      const sorted = queryRecipes(list, query);
      expect(sorted[0].name).assertEqual('Soft Portrait');
      expect(sorted[3].name).assertEqual('蓝调夜景');
      expect(list[0].name).assertEqual('Teal & Orange');
    });

    it('按发布日期倒序，空日期排最后', 0, () => {
      const query = defaultRecipeQuery();
      query.sortMode = 2;
      const sorted = queryRecipes(sample(), query);
      expect(sorted[0].name).assertEqual('蓝调夜景');
      expect(sorted[1].name).assertEqual('Teal & Orange');
      expect(sorted[3].name).assertEqual('我的胶片');
    });

    it('优化校准选项去重并限制数量', 0, () => {
      const options = pictureControlOptions(sample(), 5);
      expect(options.length).assertEqual(3);
      expect(options[0]).assertEqual('灵活颜色');
      expect(options[2]).assertEqual('单色');
      expect(pictureControlOptions(sample(), 1).length).assertEqual(1);
    });
  });
}
