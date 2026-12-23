"use strict";
const $ = selector => document.querySelector(selector);
const form = $("#taskform"), editor = $("#editor"), removeDialog = $("#remove");
const rows = $("#rows"), notice = $("#notice"), filters = [...document.querySelectorAll("[data-filter]")];
const pageSize = 10;
let page = 1, statusFilter = "", current, timer, requestNumber = 0, saving = false;

async function api(url, method = "GET", data) {
  const options = {method, cache: "no-store", signal: AbortSignal.timeout(12000)};
  if (data) {
    options.headers = {"Content-Type": "application/json"};
    options.body = JSON.stringify(data);
  }
  let response;
  try {
    response = await fetch("/api/" + url, options);
  } catch {
    throw Error("Нет ответа от сервера. Обновите список перед повторной отправкой.");
  }
  if (response.status === 204) return;
  const result = await response.json().catch(() => null);
  if (!response.ok || !result) throw Error(result?.error || "Ошибка сервера " + response.status);
  return result;
}

function localDate(d) {
  return [d.getFullYear(), String(d.getMonth()+1).padStart(2,"0"),
    String(d.getDate()).padStart(2,"0")].join("-");
}

function displayDate(value) {
  return new Date(value).toLocaleString("ru-RU", {dateStyle:"short", timeStyle:"short"});
}

function openEditor(task = null) {
  current = task;
  form.reset();
  for (const key of ["title","description","status","due_date"]) {
    if (task) form.elements[key].value = task[key] ?? "";
  }
  $("#caption").textContent = task ? "Редактирование задачи" : "Новая задача";
  $("#dates").textContent = task ? "Создана " + displayDate(task.created_at) +
    " · Изменена " + displayDate(task.updated_at) : "";
  form.querySelector("[role=alert]").textContent = "";
  editor.showModal();
}

function render(task) {
  const row = $("#row").content.firstElementChild.cloneNode(true);
  row.querySelector("h3").textContent = task.title;
  row.querySelector("p").textContent = task.description;
  const due = row.querySelector("time");
  if (task.due_date) {
    const late = task.status !== "done" && task.due_date < localDate(new Date());
    due.dateTime = task.due_date;
    due.classList.toggle("overdue", late);
    due.textContent = (late ? "Просрочена · " : "До ") + task.due_date.split("-").reverse().join(".");
  } else due.textContent = "Без срока";
  const select = row.querySelector("select");
  select.replaceChildren(...Array.from(form.elements.status.options, opt => opt.cloneNode(true)));
  select.value = select.dataset.status = task.status;
  select.setAttribute("aria-label", "Статус задачи " + task.title);
  select.onchange = async () => {
    select.disabled = true;
    try {
      await api("tasks/" + task.id, "PATCH", {status:select.value});
      await refresh();
    } catch (error) {
      select.value = task.status;
      notice.textContent = error.message;
    } finally { select.disabled = false; }
  };
  row.querySelector(".edit").onclick = () => openEditor(task);
  row.querySelector(".timeline").onclick = () => openHistory(task);
  row.querySelector(".trash").onclick = () => {
    current = task;
    $("#subject").textContent = task.title;
    removeDialog.querySelector("[role=alert]").textContent = "";
    removeDialog.showModal();
  };
  return row;
}

async function refresh() {
  clearTimeout(timer);
  const number = ++requestNumber;
  const params = new URLSearchParams({page, per_page:pageSize, q:$("#query").value.trim()});
  if (statusFilter) params.set("status", statusFilter);
  notice.textContent = "Загрузка…";
  $("#prev").disabled = $("#next").disabled = true;
  try {
    const [list, stats] = await Promise.all([api("tasks?" + params), api("statistics")]);
    if (number !== requestNumber) return;
    if (!list.items.length && page > 1) {
      page = Math.max(1, Math.ceil(list.total/pageSize));
      return refresh();
    }
    for (const button of filters) {
      button.querySelector("b").textContent = stats[button.dataset.filter || "total"];
    }
    rows.replaceChildren(...list.items.map(render));
    notice.textContent = list.items.length ? "" : stats.total ?
      "По этим условиям задач нет. Измените поиск или фильтр." : "Задач пока нет. Создайте первую задачу.";
    $("#count").textContent = list.total ? "Страница " + page + " из " +
      Math.ceil(list.total/pageSize) + " · Задач: " + list.total : "";
    $("#prev").disabled = page === 1;
    $("#next").disabled = page * pageSize >= list.total;
  } catch (error) {
    if (number !== requestNumber) return;
    rows.replaceChildren();
    $("#count").textContent = "";
    for (const button of filters) button.querySelector("b").textContent = "—";
    notice.textContent = error.message;
  }
}

function choose(value) {
  statusFilter = value;
  page = 1;
  for (const button of filters) button.setAttribute("aria-pressed", String(button.dataset.filter === value));
}

for (const dialog of [editor, removeDialog]) {
  dialog.querySelector(".cancel").onclick = () => dialog.close();
  dialog.oncancel = event => { if (saving) event.preventDefault(); };
  dialog.querySelector("form").onsubmit = async event => {
    event.preventDefault();
    if (saving) return;
    saving = true;
    const buttons = dialog.querySelectorAll("button");
    buttons.forEach(b => b.disabled = true);
    try {
      if (dialog === removeDialog) {
        await api("tasks/" + current.id, "DELETE");
      } else {
        const data = Object.fromEntries(new FormData(form));
        data.title = data.title.trim();
        if (!data.title) throw Error("Введите название задачи");
        data.due_date = data.due_date || null;
        if (current) {
          for (const key of Object.keys(data)) if (data[key] === current[key]) delete data[key];
          if (Object.keys(data).length) await api("tasks/" + current.id, "PATCH", data);
        } else {
          await api("tasks", "POST", data);
          choose("");
          $("#query").value = "";
        }
      }
      dialog.close();
      await refresh();
    } catch (error) {
      dialog.querySelector("[role=alert]").textContent = error.message;
    } finally {
      saving = false;
      buttons.forEach(b => b.disabled = false);
    }
  };
}

$("#today").textContent = new Date().toLocaleDateString("ru-RU", {day:"numeric", month:"long", year:"numeric"});
$("#add").onclick = () => openEditor();
$("#reload").onclick = refresh;
$("#prev").onclick = () => { page--; refresh(); };
$("#next").onclick = () => { page++; refresh(); };
for (const button of filters) button.onclick = () => { choose(button.dataset.filter); refresh(); };
$("#query").oninput = () => {
  clearTimeout(timer);
  page = 1;
  requestNumber++;
  $("#prev").disabled = $("#next").disabled = true;
  timer = setTimeout(refresh, 300);
};
refresh();

const journal = $("#history");
let historyPage, historyPath, historyPoll, historySequence = 0;
const labels = {created:"Создана", updated:"Изменена", deleted:"Удалена"};
const fields = {title:"Название", description:"Описание", status:"Статус", due_date:"Срок"};
function renderEvent(item) {
  const box = document.createElement("section");
  const {before, after} = item.payload;
  const title = document.createElement("h3");
  title.textContent = labels[item.action] + " · " + (after || before).title;
  const stamp = document.createElement("time");
  stamp.textContent = displayDate(item.created_at);
  box.append(title, stamp);
  const statuses = {new:"Новая", in_progress:"В работе", done:"Выполнена"};
  for (const [field, label] of Object.entries(fields)) {
    if (before && after && before[field] === after[field]) continue;
    const value = task => field === "status" ? statuses[task[field]] : task[field] || "—";
    const line = document.createElement("p");
    line.textContent = label + ": " + [before, after].filter(Boolean).map(value).join(" → ");
    box.append(line);
  }
  return box;
}

async function loadHistory(attempt = 0) {
  clearTimeout(historyPoll);
  const seq = ++historySequence;
  const state = $("#historyState");
  if (!attempt) {
    $("#events").replaceChildren();
    state.textContent = "Загрузка…";
  }
  $("#historyBack").disabled = $("#historyNext").disabled = true;
  try {
    const data = await api(historyPath + "?per_page=5&page=" + historyPage);
    if (!journal.open || seq !== historySequence) return;
    $("#events").replaceChildren(...data.items.map(renderEvent));
    state.textContent = data.total ? "Страница " + historyPage + " из " + Math.ceil(data.total/5)
      : "Изменений пока нет";
    if (data.pending) {
      state.textContent += " · Ожидают записи: " + data.pending;
      if (attempt < 5) historyPoll = setTimeout(() => loadHistory(attempt + 1), 2500);
      else state.textContent += ". Обновите позже.";
    }
    $("#historyBack").disabled = historyPage === 1;
    $("#historyNext").disabled = historyPage * 5 >= data.total;
  } catch (error) {
    if (seq === historySequence) state.textContent = error.message;
  }
}
function openHistory(task) {
  historyPage = 1;
  historyPath = task ? "tasks/" + task.id + "/history" : "history";
  $("#historyTitle").textContent = task ? "История задачи" : "Все изменения";
  journal.showModal();
  loadHistory();
}
journal.onclose = () => { historySequence++; clearTimeout(historyPoll); };
$("#allHistory").onclick = () => openHistory();
$("#historyBack").onclick = () => { historyPage--; loadHistory(); };
$("#historyNext").onclick = () => { historyPage++; loadHistory(); };
$("#historyReload").onclick = () => loadHistory();
$("#closeHistory").onclick = () => journal.close();
