// These are the two measured Switchback inputs described on pages 6–7.
const examples: [number, number, string][] = [
  [160, 408, 'You hit the first hazard and stall for 24 racing ticks.'],
  [159, 337, 'Your next boost takes you past the hazard without a stall.']
]
const buttons = document.querySelectorAll<HTMLButtonElement>('[data-delay]')
function choose(delay: number) {
  const [progress, finish, explanation] = examples[delay]
  for (const button of buttons) button.setAttribute('aria-pressed', String(Number(button.dataset.delay) === delay))
  document.querySelector<HTMLElement>('#position')!.textContent = String(progress)
  document.querySelector<HTMLElement>('#finish')!.textContent = String(finish)
  document.querySelector<HTMLElement>('#explanation')!.textContent = explanation
}
for (const button of buttons) button.addEventListener('click', () => choose(Number(button.dataset.delay)))
let beforePrint = 0
window.addEventListener('beforeprint', () => {
  beforePrint = Number(document.querySelector<HTMLButtonElement>('[data-delay][aria-pressed=true]')!.dataset.delay)
  choose(0)
})
window.addEventListener('afterprint', () => {
  choose(beforePrint)
})

// The sticker redraws only when the reader moves the slider. No autoplay.
const art = document.querySelector<HTMLImageElement>('#sticker-art')!
const canvas = document.querySelector<HTMLCanvasElement>('#zoom')!
const ctx = canvas.getContext('2d', { alpha: false })!
const range = document.querySelector<HTMLInputElement>('#depth')!
const palette = getComputedStyle(document.documentElement)
const color = (name: string) => palette.getPropertyValue('--lemurs-' + name).trim()
const ink = color('cover')
const colors = ['ochre', 'orange', 'brick', 'wine', 'smoke'].map(color)

// One copy maps into the next under f(v) = p + s(v − p).
// The camera follows the fractional iterate f^z. At z + 1 the next
// copy occupies precisely the same pixels the previous one did at z.
const s = 0.17
const cx = 627, cy = 627
const tx = 631.3 - cx * s
const ty = 862 - cy * s
const px = tx / (1 - s), py = ty / (1 - s)

function label(){
  ctx.save()
  ctx.beginPath()
  ctx.roundRect(533.6,694,195.3,336,8)
  ctx.clip()
  ctx.fillStyle = ink
  ctx.fillRect(533,693,197,338)
  ctx.lineWidth = 13
  for(let i=0;i<colors.length;i++){
    ctx.strokeStyle = colors[i]
    const dy = 12*i
    ctx.beginPath()
    ctx.moveTo(529,701 + dy)
    ctx.bezierCurveTo(607,701 + dy,655,681 + dy,735,689 + dy)
    ctx.stroke()
    ctx.beginPath()
    ctx.moveTo(529,1037 - dy)
    ctx.bezierCurveTo(608,1043 - dy,664,1024 - dy,735,1023 - dy)
    ctx.stroke()
  }
  ctx.restore()
}

function draw(z: number){
  const phase = z - Math.floor(z)
  const zoom = s ** (-phase)
  const unit = canvas.width / 1254
  ctx.resetTransform()
  ctx.fillStyle = ink
  ctx.fillRect(0,0,canvas.width,canvas.height)
  ctx.imageSmoothingEnabled = true
  ctx.imageSmoothingQuality = 'high'
  ctx.translate(canvas.width/2,canvas.height/2)
  ctx.scale(unit,unit)
  ctx.translate(px-cx,py-cy)
  ctx.scale(zoom,zoom)
  ctx.translate(-px,-py)
  for(let layer=0; layer<6; layer++){
    ctx.drawImage(art,0,0,1254,1254)
    if (zoom * s ** layer * 195 * unit < 2) break
    label()
    ctx.translate(tx,ty)
    ctx.scale(s,s)
  }
}

function scrub() {
  const depth = range.valueAsNumber / 1000
  range.setAttribute('aria-valuetext', depth === 0 ? 'Original view' :
    depth === 1 ? 'One complete repeat' : Math.round(depth * 100) + '% of the way into the label')
  canvas.hidden = depth === 0
  if (!canvas.hidden) draw(depth)
}
art.decode().then(() => {
  document.querySelector<HTMLElement>('.zoom-controls')!.hidden = false
  range.addEventListener('input', scrub)
  document.querySelector<HTMLButtonElement>('#reset')!.addEventListener('click', () => {
    range.value = "0"
    scrub()
  })
  scrub()
})
