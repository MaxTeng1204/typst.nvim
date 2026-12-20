const { chromium } = require("playwright-core")

async function test() {
  const browser = await chromium.launch({ channel: "chrome", headless: true })
  try {
    const page = await browser.newPage()
    page.setDefaultTimeout(8000)
    await page.goto(process.argv[2])
    await page.getByText("Page number 1", { exact: true }).first().waitFor()
    console.log("ready")
    const text = page.getByText("A long line of words on page number 5", { exact: true }).last()
    // A locator click would scroll automatically and mask broken forward sync.
    await page.waitForFunction(() => Array.from(document.querySelectorAll(".tsel")).some(el => {
      const box = el.getBoundingClientRect()
      return el.textContent.endsWith("words on page number 5") && box.top > 0 && box.bottom < innerHeight
    }))
    await text.waitFor({ state: "visible" })
    await text.evaluate(el => new Promise(resolve => {
      let last = el.getBoundingClientRect().top
      function stable() {
        const top = el.getBoundingClientRect().top
        if (top === last) return resolve()
        last = top
        requestAnimationFrame(stable)
      }
      requestAnimationFrame(stable)
    }))
    const box = await text.boundingBox()
    await page.mouse.dblclick(box.x + box.width * 0.72, box.y + box.height / 2)
  } finally {
    await browser.close()
  }
}

test().catch(error => { console.error(error); process.exitCode = 1 })
