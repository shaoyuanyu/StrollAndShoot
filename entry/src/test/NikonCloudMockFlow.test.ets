import { describe, it, expect } from '@ohos/hypium';
import { NikonCloudService } from '../main/ets/services/NikonCloudService';
import type { NikonCamera, NikonRecipe, NikonRecipeBook } from '../main/ets/model/NikonCloudModels';

/** 演示数据里的某条方案。 */
function recipeById(recipes: NikonRecipe[], id: string): NikonRecipe {
  for (const recipe of recipes) {
    if (recipe.id === id) return recipe;
  }
  return recipes[0];
}

function findBook(books: NikonRecipeBook[], id: string): NikonRecipeBook {
  for (const book of books) {
    if (book.id === id) return book;
  }
  return books[0];
}

export default function nikonCloudMockFlowTest() {
  describe('NikonCloudService 离线演示流程', () => {
    it('登录演示、方案册增删改与移入', 0, async () => {
      const svc = NikonCloudService.getInstance();
      await svc.enterDemo();
      expect(svc.state).assertEqual('ready');
      expect(svc.recipes.length).assertEqual(15);
      expect(svc.books.length).assertEqual(3);
      expect(svc.cameras.length).assertEqual(2);
      expect(svc.slots.length).assertEqual(9);

      // 访问码在演示模式下固定，不联网。
      await svc.loadAccessCode();
      expect(svc.accessCode !== '').assertTrue();

      // 新建方案册。
      const created = await svc.createBook('测试方案册');
      expect(created).assertTrue();
      expect(svc.books.length).assertEqual(4);
      let bookId = '';
      for (const book of svc.books) {
        if (book.name === '测试方案册') bookId = book.id;
      }
      expect(bookId !== '').assertTrue();

      // 改名。
      const renamed = await svc.renameBook(findBook(svc.books, bookId), '改名后的方案册');
      expect(renamed).assertTrue();
      expect(findBook(svc.books, bookId).name).assertEqual('改名后的方案册');

      // 移入一条已保存方案，再切到该方案册验证成员。
      const target = recipeById(svc.recipes, 'demo-s1');
      const moved = await svc.addRecipeToBook(target, findBook(svc.books, bookId));
      expect(moved).assertTrue();
      await svc.selectBook(bookId);
      expect(svc.savedRecipes.length).assertEqual(1);
      expect(svc.savedRecipes[0].id).assertEqual('demo-s1');

      // 删除方案册回到「全部方案」。
      const deleted = await svc.deleteBook(findBook(svc.books, bookId));
      expect(deleted).assertTrue();
      expect(svc.books.length).assertEqual(3);
      expect(svc.selectedBookId).assertEqual('');
      expect(svc.savedRecipes.length).assertEqual(3);
    });

    it('已保存方案改名走本地演示分支', 0, async () => {
      const svc = NikonCloudService.getInstance();
      if (svc.state !== 'ready') await svc.enterDemo();
      const ok = await svc.renameSavedRecipe('demo-s1', '改名后的方案');
      expect(ok).assertTrue();
      let found = '';
      for (const saved of svc.savedRecipes) {
        if (saved.id === 'demo-s1') found = saved.name;
      }
      expect(found).assertEqual('改名后的方案');
      // 空名称被拒绝。
      const empty = await svc.renameSavedRecipe('demo-s1', '   ');
      expect(empty).assertFalse();
      expect(svc.actionError !== '').assertTrue();
    });

    it('满槽相机的替换保持槽位顺序', 0, async () => {
      const svc = NikonCloudService.getInstance();
      if (svc.state !== 'ready') await svc.enterDemo();
      const camera: NikonCamera = svc.cameras[0];
      // 4 + 4 = 8，再加一条到 9，构造满槽。
      camera.recipeIds = [
        'demo-01', 'demo-02', 'demo-03', 'demo-s1', 'demo-s2',
        'demo-04', 'demo-05', 'demo-06', 'demo-07'
      ];
      svc.selectCamera(camera.deviceId);
      expect(svc.cameraFreeSlots(camera)).assertEqual(0);
      expect(svc.slots[0].recipe !== null).assertTrue();

      const replacement = recipeById(svc.recipes, 'demo-08');
      const ok = await svc.replaceCameraRecipe(replacement, camera, 'demo-01', true);
      expect(ok).assertTrue();
      expect(camera.recipeIds.length).assertEqual(9);
      expect(camera.recipeIds[0]).assertEqual('demo-08');
      expect(camera.recipeIds[1]).assertEqual('demo-02');

      const slots = svc.cameraSlots(camera);
      expect(slots.length).assertEqual(9);
      const first = slots[0].recipe;
      expect(first !== null).assertTrue();
      if (first !== null) expect(first.id).assertEqual('demo-08');
    });
  });
}
