/**
 * 灵感库的本地搜索、筛选与排序。
 *
 * 接口只给一份完整的公开方案列表（当前 144 条），搜索/筛选全部在本地做，
 * 不额外打请求；排序也以本地名称与发布日期为准，不用服务端 sortType。
 */
import { NikonRecipe } from '../model/NikonCloudModels';

/** 灵感库当前的搜索条件；页面每次改动整体替换，方便状态刷新。 */
export interface NikonRecipeQuery {
  /** 搜索词，匹配方案名、作者与简介。 */
  text: string;
  /** '' 全部；'nikon' 尼康官方；'other' 其他创作者；'mine' 我的方案。 */
  creatorKind: string;
  /** 优化校准名称；空字符串表示全部。 */
  pictureControl: string;
  /** 0 默认顺序，1 按名称，2 按发布日期（新 → 旧）。 */
  sortMode: number;
}

export function defaultRecipeQuery(): NikonRecipeQuery {
  return { text: '', creatorKind: '', pictureControl: '', sortMode: 0 };
}

export function hasActiveFilter(query: NikonRecipeQuery): boolean {
  return query.text.trim() !== '' || query.creatorKind !== '' ||
    query.pictureControl !== '' || query.sortMode !== 0;
}

function matchesText(recipe: NikonRecipe, keyword: string): boolean {
  if (keyword === '') return true;
  const lower = keyword.toLowerCase();
  if (recipe.name.toLowerCase().includes(lower)) return true;
  if (recipe.creator.toLowerCase().includes(lower)) return true;
  if (recipe.description.toLowerCase().includes(lower)) return true;
  return recipe.outline.toLowerCase().includes(lower);
}

function compareName(a: NikonRecipe, b: NikonRecipe): number {
  const left = a.name.toLowerCase();
  const right = b.name.toLowerCase();
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

function compareDate(a: NikonRecipe, b: NikonRecipe): number {
  if (a.dateText === b.dateText) return 0;
  if (a.dateText === '') return 1;
  if (b.dateText === '') return -1;
  return a.dateText < b.dateText ? 1 : -1;
}

/** 过滤 + 排序；返回新数组，不改动传入列表。 */
export function queryRecipes(recipes: NikonRecipe[], query: NikonRecipeQuery): NikonRecipe[] {
  const keyword = query.text.trim();
  const result: NikonRecipe[] = [];
  for (const recipe of recipes) {
    if (query.creatorKind !== '' && recipe.creatorKind !== query.creatorKind) continue;
    if (query.pictureControl !== '' && recipe.pictureControlName !== query.pictureControl) continue;
    if (!matchesText(recipe, keyword)) continue;
    result.push(recipe);
  }
  if (query.sortMode === 1) {
    result.sort(compareName);
  } else if (query.sortMode === 2) {
    result.sort(compareDate);
  }
  return result;
}

/**
 * 灵感库可选的优化校准，按出现顺序去重；超过 limit 后只保留前 limit 个，
 * 避免筛选面板被几十个长名字撑满。
 */
export function pictureControlOptions(recipes: NikonRecipe[], limit: number): string[] {
  const result: string[] = [];
  for (const recipe of recipes) {
    const name = recipe.pictureControlName.trim();
    if (name === '') continue;
    if (result.indexOf(name) >= 0) continue;
    result.push(name);
    if (result.length >= limit) break;
  }
  return result;
}
