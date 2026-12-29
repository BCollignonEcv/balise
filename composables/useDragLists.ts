import type { Ref } from 'vue'

interface DragListsOptions {
  /** Sélecteur des lignes. Chacune porte data-id et contient une poignée .drag-handle. */
  item: string
  /** Sélecteur des listes. Chacune porte data-key (et data-folded si elle est repliée) et se trouve dans une carte .panel. */
  list: string
  disabled?: Ref<boolean>
  /** Ce qui se saisit. Par défaut la poignée ; si c'est un lien, le glisser n'ouvre pas la page. */
  handle?: string
  /** Zone qui accepte la dépose autour d'une liste. Par défaut sa carte. */
  zone?: string
  /** false : on change seulement de liste, l'ordre à l'intérieur ne se choisit pas. */
  sort?: boolean
  /** index : position dans la liste d'arrivée, sans compter la ligne déplacée. */
  onMove: (id: string, listKey: string, index: number) => void
}

/** Distance à parcourir avant de considérer que c'est un déplacement et non un appui. */
const THRESHOLD = 4
/** Zone, en haut et en bas de l'écran, où la page défile toute seule. */
const SCROLL_EDGE = 90

/**
 * Glisser-déposer entre plusieurs listes, à la souris ou au doigt. Les lignes ne bougent
 * jamais dans la page : une copie suit le pointeur, et seules les données changent à la fin.
 * Le clavier est à la charge de la page.
 */
export function useDragLists(options: DragListsOptions) {
  const handle = options.handle ?? '.drag-handle'
  const zoneOf = (list: Element) => list.closest(options.zone ?? '.panel')

  let drag: {
    pointerId: number
    item: HTMLElement
    startX: number
    startY: number
    x: number
    y: number
    clone: HTMLElement | null
    line: HTMLElement | null
    target: { list: HTMLElement; index: number } | null
    frame: number
  } | null = null

  function onDown(event: PointerEvent) {
    if (drag || event.button !== 0 || options.disabled?.value) return
    const item = (event.target as Element).closest?.(handle)?.closest<HTMLElement>(options.item)
    if (!item) return
    const { clientX: x, clientY: y, pointerId } = event
    drag = { pointerId, item, startX: x, startY: y, x, y, clone: null, line: null, target: null, frame: 0 }
    window.addEventListener('pointermove', onMove)
    window.addEventListener('pointerup', onUp)
    window.addEventListener('pointercancel', stop)
    window.addEventListener('keydown', onKey, true)
  }

  function begin() {
    if (!drag) return
    const rect = drag.item.getBoundingClientRect()
    const root = drag.item.closest('.admin') ?? document.body
    const clone = drag.item.cloneNode(true) as HTMLElement
    clone.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'))
    clone.setAttribute('aria-hidden', 'true')
    clone.classList.add('drag-clone')
    Object.assign(clone.style, { left: `${rect.left}px`, top: `${rect.top}px`, width: `${rect.width}px` })
    const line = document.createElement('div')
    line.className = 'drag-line'
    root.append(clone, line)
    drag.clone = clone
    drag.line = line
    drag.item.classList.add('drag-ghost')
    document.documentElement.classList.add('is-dragging')
    drag.frame = requestAnimationFrame(tick)
  }

  function onMove(event: PointerEvent) {
    if (!drag || event.pointerId !== drag.pointerId) return
    drag.x = event.clientX
    drag.y = event.clientY
    if (!drag.clone && Math.hypot(drag.x - drag.startX, drag.y - drag.startY) < THRESHOLD) return
    if (!drag.clone) begin()
    update()
  }

  /** Ce qui défile autour de la ligne : le menu, sinon la page. */
  function scroller(el: HTMLElement): Element {
    for (let p = el.parentElement; p; p = p.parentElement) {
      if (p.scrollHeight > p.clientHeight && /auto|scroll/.test(getComputedStyle(p).overflowY)) return p
    }
    return document.scrollingElement ?? document.documentElement
  }

  /** Défilement automatique près des bords, même si le pointeur ne bouge plus. */
  function tick() {
    if (!drag?.clone) return
    const speed = drag.y < SCROLL_EDGE ? -12 : drag.y > window.innerHeight - SCROLL_EDGE ? 12 : 0
    if (speed) {
      const box = scroller(drag.item)
      const before = box.scrollTop
      box.scrollTop += speed
      if (box.scrollTop !== before) update()
    }
    drag.frame = requestAnimationFrame(tick)
  }

  function update() {
    if (!drag?.clone || !drag.line) return
    const { x, y } = drag
    drag.clone.style.transform = `translate(${x - drag.startX}px, ${y - drag.startY}px)`

    const list = [...document.querySelectorAll<HTMLElement>(options.list)].find((el) => {
      const r = (zoneOf(el) ?? el).getBoundingClientRect()
      return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom
    })
    if (drag.target) zoneOf(drag.target.list)?.classList.remove('drag-over')
    drag.line.style.display = 'none'
    drag.target = null
    if (!list) return

    const rows = [...list.querySelectorAll<HTMLElement>(options.item)].filter(el => el !== drag!.item)
    const boxes = rows.map(el => el.getBoundingClientRect())
    // Liste repliée : on ne choisit pas la place, la ligne va à la fin.
    const folded = !list.offsetHeight || list.dataset.folded === 'true'
    const index = folded ? rows.length : boxes.filter(r => r.top + r.height / 2 < y).length
    drag.target = { list, index }
    // Liste vide ou repliée : la zone entière s'allume.
    if (options.sort === false || !rows.length || folded) {
      zoneOf(list)?.classList.add('drag-over')
      return
    }
    const box = list.getBoundingClientRect()
    const top = index < boxes.length ? boxes[index]!.top : boxes.at(-1)!.bottom
    Object.assign(drag.line.style, { display: 'block', left: `${box.left}px`, top: `${top - 1}px`, width: `${box.width}px` })
  }

  function onUp(event: PointerEvent) {
    if (!drag || event.pointerId !== drag.pointerId) return
    const id = drag.item.dataset.id
    const key = drag.target?.list.dataset.key
    const index = drag.target?.index ?? 0
    if (drag.clone) swallowClick()
    stop()
    // Une fois le geste terminé : onMove peut ouvrir une fenêtre de confirmation.
    if (id && key) setTimeout(() => options.onMove(id, key, index))
  }

  /** Le relâchement compte aussi comme un clic : sans cela, déplacer un lien ouvrirait sa page. */
  function swallowClick() {
    const block = (event: MouseEvent) => {
      event.preventDefault()
      event.stopPropagation()
    }
    window.addEventListener('click', block, { capture: true, once: true })
    setTimeout(() => window.removeEventListener('click', block, true))
  }

  function onKey(event: KeyboardEvent) {
    if (event.key === 'Escape') stop()
  }

  function stop() {
    if (!drag) return
    cancelAnimationFrame(drag.frame)
    drag.clone?.remove()
    drag.line?.remove()
    drag.item.classList.remove('drag-ghost')
    if (drag.target) zoneOf(drag.target.list)?.classList.remove('drag-over')
    document.documentElement.classList.remove('is-dragging')
    window.removeEventListener('pointermove', onMove)
    window.removeEventListener('pointerup', onUp)
    window.removeEventListener('pointercancel', stop)
    window.removeEventListener('keydown', onKey, true)
    drag = null
  }

  onMounted(() => document.addEventListener('pointerdown', onDown))
  onBeforeUnmount(() => {
    document.removeEventListener('pointerdown', onDown)
    stop()
  })
}
