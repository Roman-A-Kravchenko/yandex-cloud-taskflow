// Exercise production JavaScript using an isolated, in-memory transport.
let records = [], patches = [], fail = false;
window.fetch = async (url, opts) => {
  const {pathname, searchParams} = new URL(url, "http://localhost");
  const data = opts.body && JSON.parse(opts.body);
  if (fail) return Response.json({error:"failure"}, {status:503});
  if (pathname === "/api/history" || pathname === "/api/tasks/abc/history") {
    const before = {title:"Тест", description:"", status:"new", due_date:null};
    const after = {...before,status:"done"};
    return Response.json({total:1,pending:0,items:[{created_at:new Date(),
      action:records.length ? "updated" : "deleted",
      payload:records.length ? {before,after} : {before}}]});
  }
  if (pathname === "/api/statistics") {
    const stats = {total: records.length, done:0, in_progress:0, new:0};
    for (const t of records) stats[t.status]++;
    return Response.json(stats);
  }
  if (opts.method === "GET" && pathname === "/api/tasks") {
    const items = records.filter(t => (!searchParams.has("status") || t.status === searchParams.get("status"))
      && t.title.includes(searchParams.get("q")));
    const start = (Number(searchParams.get("page"))-1)*10;
    return Response.json({items:items.slice(start,start+10), total:items.length});
  }
  if (opts.method === "POST" && pathname === "/api/tasks") {
    records.push({...data,id:"abc",created_at:new Date(),updated_at:new Date()});
    return Response.json(records[0], {status:201});
  }
  if (pathname === "/api/tasks/abc" && opts.method === "PATCH") {
    patches.push(data);
    return Response.json(Object.assign(records[0], data));
  }
  if (pathname === "/api/tasks/abc" && opts.method === "DELETE") {
    records = [];
    return new Response(null, {status:204});
  }
  throw Error("Unexpected request");
};
window.addEventListener("load", async () => {
  const pause = (ms=30) => new Promise(resolve => setTimeout(resolve,ms));
  const check = (v,msg) => {if (!v) throw Error(msg);};
  try {
    await pause();
    check(!rows.children.length && notice.textContent.includes("пока"),"empty");
    $("#add").click();
    form.elements.title.value = "<b>Задача</b>";
    form.elements.due_date.value = "2021-01-01";
    form.requestSubmit();
    await pause();
    check($("h3").textContent === "<b>Задача</b>" && $("time.overdue"),"create / escaping / date");
    check(document.documentElement.scrollWidth <= innerWidth,"overflow");
    $(".edit").click();
    form.elements.description.value = "edited";
    form.requestSubmit();
    await pause();
    check(JSON.stringify(patches[0]) === '{"description":"edited"}',"partial update");
    $("article select").value = "done";
    $("article select").dispatchEvent(new Event("change"));
    await pause();
    check(!$("time.overdue") && patches[1].status === "done","inline update");
    $(".timeline").click();
    await pause();
    check($("#events").textContent.includes("Новая → Выполнена"),"task history");
    $("#closeHistory").click();
    filters[1].click();
    await pause();
    check(!rows.children.length,"filter");
    filters[0].click();
    await pause();
    $(".trash").click();
    $("#remove .cancel").click();
    check(records.length === 1,"cancel");
    $(".trash").click();
    $("#deleteform").requestSubmit();
    await pause();
    check(!records.length && !rows.children.length,"delete");
    $("#allHistory").click();
    await pause();
    check($("#events").textContent.includes("Удалена"),"deleted task history");
    $("#closeHistory").click();
    records = Array.from({length:11}, (_,i) => ({title:"Demo "+i,status:"new",description:""}));
    $("#reload").click();
    await pause();
    $("#next").click();
    await pause();
    check(rows.children.length === 1 && $("h3").textContent === "Demo 10","pagination");
    $("#query").value = "Demo 5";
    $("#query").dispatchEvent(new Event("input"));
    await pause(400);
    check(rows.children.length === 1 && $("h3").textContent === "Demo 5","search");
    fail = true;
    $("#reload").click();
    await pause();
    check(notice.textContent === "failure","error");
    document.body.dataset.result = "pass";
  } catch (e) { document.body.dataset.result = "error " + e.message; }
});
