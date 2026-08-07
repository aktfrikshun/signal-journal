import { application } from "controllers/application"
import AgGridTableController from "controllers/ag_grid_table_controller"

application.register("ag-grid-table", AgGridTableController)

export { application }
