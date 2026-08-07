import { Controller } from "@hotwired/stimulus"
import { createGrid } from "ag-grid-community"

export default class extends Controller {
  static values = {
    height: { type: String, default: "440px" }
  }

  connect() {
    this.sourceTable = this.element.querySelector("table")
    if (!this.sourceTable || this.element.dataset.agGridReady === "true") return

    const parsed = this.parseTable()
    if (parsed.columnDefs.length === 0) return

    this.gridHost = document.createElement("div")
    this.gridHost.className = "ag-theme-quartz app-ag-grid"
    this.gridHost.style.height = this.heightValue
    this.gridHost.style.width = "100%"
    this.element.prepend(this.gridHost)

    this.gridApi = createGrid(this.gridHost, {
      columnDefs: parsed.columnDefs,
      rowData: parsed.rowData,
      defaultColDef: {
        sortable: true,
        filter: true,
        resizable: true,
        minWidth: 120,
        flex: 1,
        wrapHeaderText: true,
        autoHeaderHeight: true
      },
      animateRows: true,
      rowHeight: 46,
      pagination: parsed.rowData.length > 15,
      paginationPageSize: 15,
      suppressCellFocus: true
    })

    this.sourceTable.hidden = true
    this.element.dataset.agGridReady = "true"
  }

  disconnect() {
    this.gridApi?.destroy?.()
  }

  parseTable() {
    const headerCells = Array.from(this.sourceTable.querySelectorAll("thead th"))
    const columnDefs = headerCells.map((cell, index) => {
      const field = cell.dataset.field || `column_${index}`
      const numeric = cell.dataset.type === "number"

      return {
        headerName: cell.textContent.trim(),
        field,
        filter: numeric ? "agNumberColumnFilter" : "agTextColumnFilter",
        valueParser: numeric ? ((params) => Number(params.newValue)) : undefined,
        comparator: numeric ? ((a, b) => Number(a || 0) - Number(b || 0)) : undefined,
        cellRenderer: (params) => {
          const html = params.data?.[`${field}__html`]
          if (html && html !== params.value) {
            const wrapper = document.createElement("div")
            wrapper.innerHTML = html
            return wrapper
          }

          return params.value ?? "—"
        }
      }
    })

    const rowData = Array.from(this.sourceTable.querySelectorAll("tbody tr")).map((row) => {
      const data = {}
      Array.from(row.children).forEach((cell, index) => {
        const field = columnDefs[index]?.field
        if (!field) return

        data[field] = cell.textContent.replace(/\s+/g, " ").trim()
        data[`${field}__html`] = cell.innerHTML.trim()
      })
      return data
    })

    return { columnDefs, rowData }
  }
}
