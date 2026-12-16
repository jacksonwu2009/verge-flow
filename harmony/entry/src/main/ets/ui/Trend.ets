// SPDX-License-Identifier: GPL-3.0-only
@Component
export struct Trend {
  @Prop @Watch('refresh') values: number[] = []
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private refresh(): void {
    const w = this.canvas.width
    const h = this.canvas.height
    if (w < 1 || h < 1) { return }
    this.canvas.clearRect(0,0,w,h)
    this.canvas.strokeStyle='#207F91BC'
    this.canvas.lineWidth=1
    for (let i=0;i<3;i++) {
      this.canvas.beginPath()
      this.canvas.moveTo(0,i*(h-3)/2+1)
      this.canvas.lineTo(w,i*(h-3)/2+1)
      this.canvas.stroke()
    }
    const max = Math.max(1,...this.values)
    this.canvas.beginPath()
    this.canvas.moveTo(0,h-2)
    for (let i=0;i<30;i++) {
      const amount = this.values[i-30+this.values.length] ?? 0
      this.canvas.lineTo(w*(i+1)/30,h-2-(h-6)*amount/max)
    }
    this.canvas.strokeStyle='#637DE4'
    this.canvas.lineWidth=1.6
    this.canvas.stroke()
    this.canvas.lineTo(w,h)
    this.canvas.lineTo(0,h)
    this.canvas.closePath()
    const gradient=this.canvas.createLinearGradient(0,0,0,h)
    gradient.addColorStop(0,'#516781FF')
    gradient.addColorStop(1,'#056781FF')
    this.canvas.fillStyle=gradient
    this.canvas.fill()
  }
  build() {
    Canvas(this.canvas).width('100%').height(47).onReady(() => { this.refresh() })
  }
}
