// Removes every event of one install, such as a test phone's. On Fly:
//   fly ssh console -a vantage-rollout -C "node scripts/delete-install.mjs <install_id>"
import { openStore } from "../store.mjs";

const id = process.argv[2];
if (!id) {
  console.error("Usage: node scripts/delete-install.mjs <install_id>");
  process.exit(1);
}
const store = openStore(process.env.DB_PATH ?? "data/rollout.db");
console.log(`Removed ${store.deleteInstall(id)} events of ${id}.`);
store.close();
