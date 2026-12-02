import sys, asyncio
from playwright.async_api import async_playwright
async def main(src, out, w, h):
    async with async_playwright() as p:
        b = await p.chromium.launch()
        pg = await b.new_page(viewport={"width": int(w), "height": int(h)})
        await pg.goto("file://" + src)
        await pg.wait_for_timeout(300)
        await pg.screenshot(path=out, full_page=True, omit_background=len(sys.argv) > 5)
        await b.close()
asyncio.run(main(*sys.argv[1:5]))
