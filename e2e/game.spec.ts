import { expect, test, type Page } from '@playwright/test';

async function enterWorld(page: Page): Promise<void> {
  await page.goto('/?mode=solo', { waitUntil: 'load' });
  const enter = page.getByRole('button', { name: /Enter the valley/i });
  await enter.waitFor({ state: 'visible', timeout: 20_000 }).catch(() => undefined);
  if (await enter.count()) await enter.click();
  await expect(page.locator('.brand-mark')).toHaveText('GENESIS');
  await expect(page.locator('#world')).toBeVisible();
  await page.waitForTimeout(1200);
}

async function snapshot(page: Page): Promise<{
  mode: string;
  tick: number;
  weather: string;
  marketFood: number;
  selected: string | null;
  fps: number;
}> {
  return page.evaluate(() => {
    const g = (window as unknown as { __genesis: { store: { getSnapshot: () => any } } }).__genesis;
    const state = g.store.getSnapshot();
    return {
      mode: state.mode,
      tick: state.state.tick,
      weather: state.state.weather.kind,
      marketFood: state.state.market.inventory.food,
      selected: state.selectedCharacterId,
      fps: state.fps
    };
  });
}

async function findVillager(page: Page): Promise<{ x: number; y: number; id: string } | null> {
  return page.evaluate(() => {
    const g = (window as unknown as {
      __genesis: { scene: { scene: { pick: (x: number, y: number, p: (mesh: any) => boolean) => any } } };
    }).__genesis;
    const scene = g.scene.scene;
    for (let y = 140; y < 780; y += 6) {
      for (let x = 240; x < 1080; x += 6) {
        const pick = scene.pick(x, y, (mesh: any) => !!mesh.metadata?.characterId);
        if (pick?.hit) {
          return { x, y, id: pick.pickedMesh.metadata.characterId as string };
        }
      }
    }
    return null;
  });
}

test.describe('GENESIS offline client', () => {
  // CI runners have no GPU: WebGL falls back to software rendering, which is
  // slow enough at default quality to starve the page. Start at the lowest
  // graphics settings there. Local runs keep the player defaults.
  test.beforeEach(async ({ page }) => {
    if (!process.env.CI) return;
    await page.addInitScript(() => {
      window.localStorage.setItem(
        'genesis.graphics',
        JSON.stringify({
          quality: 'low',
          fpsCap: 15,
          shadowQuality: 'off',
          resolutionScale: 1,
          vegetationDensity: 0.2
        })
      );
    });
  });

  test('loads the valley, advances time and has no uncaught errors', async ({ page }) => {
    const errors: string[] = [];
    page.on('pageerror', (error) => errors.push(error.message));
    await enterWorld(page);
    const before = await snapshot(page);
    expect(before.mode).toBe('solo');
    expect(before.weather).toBe('clear');
    expect(before.marketFood).toBeGreaterThan(0);
    await page.waitForTimeout(1600);
    const after = await snapshot(page);
    expect(after.tick).toBeGreaterThan(before.tick);
    expect(errors).toEqual([]);
  });

  test('selects a villager in the 3D scene and shows reasoning', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.speed-btn').first().click();
    await page.waitForTimeout(500);
    const target = await findVillager(page);
    expect(target).not.toBeNull();
    if (!target) return;
    await page.mouse.click(target.x, target.y);
    await expect(page.locator('.inspector .status-chip')).toBeVisible();
    await expect(page.locator('.inspector')).toContainText('Needs');
    await expect(page.locator('.inspector')).toContainText('Faith');
    const state = await snapshot(page);
    expect(state.selected).toBe(target.id);
  });

  test('a miracle tool changes the weather and shows rain feedback', async ({ page }) => {
    await enterWorld(page);
    await page.getByRole('tab', { name: 'Miracles' }).click();
    await page.getByRole('button', { name: 'Rain', exact: true }).click();
    await page.mouse.click(700, 560);
    await expect(page.locator('.rain-overlay')).toBeVisible();
    await expect
      .poll(async () => (await snapshot(page)).weather)
      .toBe('rain');
  });

  test('the god console previews, validates and confirms a typed command', async ({ page }) => {
    await enterWorld(page);
    const before = await snapshot(page);
    await page.locator('.topbar [title="God console"]').click();
    await expect(page.locator('.console-modal')).toBeVisible();
    await page.locator('.console-input textarea').fill('create food for the market');
    await page.getByRole('button', { name: 'Interpret' }).click();
    await expect(page.locator('.proposal-list')).toContainText(/Create 60 Food/);
    const confirm = page.getByRole('button', { name: /Confirm and act/i });
    await expect(confirm).toBeEnabled();
    await confirm.click();
    await expect(page.locator('.console-modal')).toHaveCount(0);
    await expect.poll(async () => (await snapshot(page)).marketFood).toBeGreaterThan(before.marketFood);
  });

  test('settings explain that the browser build has no inference', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.topbar [title="Settings"]').click();
    await expect(page.getByRole('heading', { name: 'Settings' })).toBeVisible();
    await page.locator('.tabs button', { hasText: 'Local AI' }).click();
    await expect(page.locator('.settings-body')).toContainText(/browser-only world/i);
    await page.locator('.tabs button', { hasText: 'Graphics' }).click();
    await expect(page.locator('.settings-body')).toContainText(/FPS cap/i);
    await page.locator('.settings-modal [title="Close"]').click();
    await expect(page.locator('.settings-modal')).toHaveCount(0);
  });

  test('the divine hand lifts a villager and sets them down elsewhere', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.speed-btn').first().click();
    await page.waitForTimeout(400);
    const target = await findVillager(page);
    expect(target).not.toBeNull();
    if (!target) return;
    const before = await page.evaluate(
      (id) => {
        const g = (window as unknown as { __genesis: { store: { getSnapshot: () => any } } }).__genesis;
        const character = g.store.getSnapshot().state.characters.find((entry: any) => entry.id === id);
        return { x: character.pos.x, y: character.pos.y };
      },
      target.id
    );
    await page.getByRole('tab', { name: 'Hand' }).click();
    await page.getByRole('button', { name: 'Divine Hand' }).click();
    await page.mouse.click(target.x, target.y);
    await page.mouse.click(680, 600);
    await expect
      .poll(async () => {
        return page.evaluate(
          (id) => {
            const g = (window as unknown as { __genesis: { store: { getSnapshot: () => any } } }).__genesis;
            const character = g.store.getSnapshot().state.characters.find((entry: any) => entry.id === id);
            return character ? { x: character.pos.x, y: character.pos.y } : null;
          },
          target.id
        );
      })
      .not.toEqual(before);
  });

  test('the valley oracle suggests three threads and hands one to the console', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.topbar [title="Listen to the valley"]').click();
    await expect(page.locator('.oracle-modal')).toBeVisible();
    await expect(page.locator('.oracle-card')).toHaveCount(3);
    await page.locator('.oracle-card').first().getByRole('button', { name: /Speak this/i }).click();
    await expect(page.locator('.console-modal')).toBeVisible();
    const draft = await page.locator('.console-input textarea').inputValue();
    expect(draft.length).toBeGreaterThan(3);
  });

  test('a selected villager can share a private thought', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.speed-btn').first().click();
    const target = await findVillager(page);
    expect(target).not.toBeNull();
    if (!target) return;
    await page.mouse.click(target.x, target.y);
    await expect(page.locator('.inspector .status-chip')).toBeVisible();
    await page.getByRole('button', { name: /What is on their mind|What are they dreaming/i }).click();
    await expect(page.locator('.inner-thought')).toBeVisible();
    await expect(page.locator('.inner-thought')).not.toContainText('still forming');
  });

  test('the chronicle can tell the day in its own voice', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.feed').getByRole('button', { name: /Open chronicle/i }).click();
    await page.getByRole('button', { name: /Let it speak/i }).click();
    await expect(page.locator('.voice-text')).toBeVisible();
    expect((await page.locator('.voice-text').innerText()).length).toBeGreaterThan(20);
  });

  test('opening the chronicle shows real event causes', async ({ page }) => {
    await enterWorld(page);
    await page.locator('.feed').getByRole('button', { name: /Open chronicle/i }).click();
    await expect(page.locator('.history-modal')).toBeVisible();
    await expect(page.locator('.history-modal')).toContainText(/Chronicle of/);
    const firstEvent = page.locator('.history-event').first();
    await firstEvent.click();
    await expect(page.locator('.history-detail')).toBeVisible();
    await page.locator('.history-modal [title="Close"]').click();
  });
});
