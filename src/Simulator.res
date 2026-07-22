@module("./parser") external parse: string => AstParse.parse_result = "parse"

// Monaco editor, wrapped in editor.mjs. `editor` is opaque here -- the only
// things ReScript does with the handle are push a new buffer in and dispose it.
type editor
@module("./editor") external createEditor: (Dom.element, string, string => unit) => editor = "createEditor"
@module("./editor") external setEditorValue: (editor, string) => unit = "setValue"
@module("./editor") external disposeEditor: editor => unit = "dispose"

open Verilog

@react.component
let make = () => {
  // REF: 4.5 SystemVerilog simulation reference algorithm
  // REF: execute_simulation

  let cir = Ast.vmodule_empty

  // REF: T = 0;
  // REF: initialize the values of all nets and variables;
  let sinit = build_state(cir)
  // REF: schedule all initialization events into time zero slot;
  let sinit = run_init(sinit)

  let (state, setState) = React.useState(_ => sinit)

  let handle_event = (mode, time, i, _e) => {
   setState(s => if event_active(s, time, i) { run_event(mode, s, i) } else { s })
  }

  let handle_inactive_done = (time, _e) => {
   setState(s => if inactive_done_active(s, time) { run_inactive_done(s) } else { s })
  }

  let handle_nba_done = (time, _e) => {
   setState(s => if nba_done_active(s, time) { run_nba_done(s) } else { s })
  }

  let handle_time = (_e) => {
   setState(s => if time_active(s) { run_time(s) } else { s })
  }

  let className_wrapper = (b) =>
   b ? "active" : ""

  let className_wrapper_span = (b) =>
   b ? "active-span" : ""

  let (parseState, setParseState) = React.useState(_ => Belt.Map.String.getExn(Templates.templates, "empty.sv"))

  // The Monaco instance owns the buffer; parseState mirrors it so that the
  // Parse button and the template dropdown keep working as before.
  let editorNode = React.useRef(Nullable.null)
  let editorRef = React.useRef(Nullable.null)

  React.useEffect0(() => {
   switch Nullable.toOption(editorNode.current) {
   | Some(node) =>
     let ed = createEditor(node, Belt.Map.String.getExn(Templates.templates, "empty.sv"), v => setParseState(_ => v))
     editorRef.current = Nullable.make(ed)
     Some(() => disposeEditor(ed))
   | None => None
   }
  })

  let handle_parse = (_e) => {
   let p = parse(parseState)
   //Js.log(p)

   switch p {
   | ParseOk(ss) =>
     switch Compiler.compile(Elaborator.elaborate(ss)) {
     | m =>
       let s = run_init(build_state(m))
       setState(_ => s)
     | exception Elaborator.ElaboratorError(msg) => Utils.alert("Elaboration failed: " ++ msg)
     | exception Compiler.CompileError(msg) => Utils.alert("Compilation failed: " ++ msg)
     }
   | ParseFail(err) =>
     //Js.log(err)
     Utils.alert("Could not parse the Verilog code! The parse error reporting from Ohm (i.e., the parser generator VV uses) is not very good -- so if you want to figure out what's wrong, your best option is probably to try to parse the code in a Verilog simulator. With that said, the following is the parse error message from Ohm:\n\n" ++ err)
   }
  }

  let handle_template_change = (e) => {
   let val = ReactEvent.Form.target(e)["value"]
   let src = Belt.Map.String.getExn(Templates.templates, val)
   setParseState(_ => src)
   // The change originates outside the editor, so push it into the buffer.
   switch Nullable.toOption(editorRef.current) {
   | Some(ed) => setEditorValue(ed, src)
   | None => ()
   }
   ReactEvent.Form.preventDefault(e)
  }

  let env = Belt.Array.map(Belt.Map.String.toArray(state.env), ((k, v)) => {
   <li key={ k }> { React.string(k ++ ": " ++ Ast.value_str(v)) } </li>
  })

  let cont_env = Belt.Array.mapWithIndex(state.cont_env, (i, v) => {
   <li key={ Belt.Int.toString(i) }> { React.string(Belt.Array.getExn(state.vmodule.conts, i).lhs ++ "(" ++ Belt.Int.toString(i) ++ "): " ++ Ast.value_str(v)) } </li>
  })

  let proc_env = Belt.Array.mapWithIndex(state.proc_env, (i, s) => {
   <li key={ Belt.Int.toString(i) }> { React.string("state = " ++ Pp.proc_running_state_str(s.state) ++ ", pc = " ++ Belt.Int.toString(s.pc)) } </li>
  })

  let events = Belt.Array.map(state.queue, ((qi, q)) => {
   let active_es =
    Belt.Array.mapWithIndex(q.active, (i, e) =>
     <li key={ event_key(e) }
         className={ className_wrapper_span(event_active(state, qi, i)) }>
       <span onClick={ handle_event(SingleStep, qi, i, ...) }> { Pp.event_str(state.vmodule.conts, e) } </span>
       { if event_MultiStep(state, qi, e)
        { <span className={"multistep"} onClick={ handle_event(MultiStep, qi, i, ...) }> { React.string("⏩") } </span> }
       else
        { React.null } }
     </li>)

   let inactive_es =
    Belt.Array.map(q.inactive, (e) =>
     <li key={ event_key(e) }> { Pp.event_str(state.vmodule.conts, e) } </li>)

   let nba_es =
    Belt.Array.map(q.nba, (e) =>
     <li key={ event_key(e) }> { Pp.event_str(state.vmodule.conts, e) } </li>)

   <li key={ "Time" ++ Belt.Int.toString(qi) }>
    <b>{ React.string("Time: " ++ Belt.Int.toString(qi)) }</b>
    <ul>
      <li> { React.string("Active:") } <ul> { React.array(active_es) }</ul> </li>
      <li onClick={ handle_inactive_done(qi, ...) } className={ className_wrapper(inactive_done_active(state, qi)) }> { React.string("Inactive:") } <ul> { React.array(inactive_es) }</ul> </li>
      <li onClick={ handle_nba_done(qi, ...) } className={ className_wrapper(nba_done_active(state, qi)) }>
       { React.string("NBA:") } <ul> { React.array(nba_es) }</ul>
      </li>
    </ul>
   </li>
  })

  let monitor = Pp.monitor_str(state.monitor)

  let templates = Belt.Array.map(Belt.Map.String.keysToArray(Templates.templates), k => {
   <option key={k}>{ React.string(k) }</option>
  })

  <table id="main-table">
  <tbody>
  <tr>

  <td>
   <div className="card border-warning h-100">
    <div className="card-header text-bg-warning">{ React.string("Verilog source") }</div>
    <div className="card-body">
     <div className="mb-2">
     <select className="form-select" defaultValue="empty.sv" onChange={ handle_template_change }>
      { React.array(templates) }
     </select>
     </div>
     <div className="mb-2">
     <div id="editor" ref={ReactDOM.Ref.domRef(editorNode)} />
     </div>
     <div>
     <button className="btn btn-warning" onClick={ handle_parse }>{React.string("Parse")}</button>
     </div>
    </div>
   </div>
  </td>

  <td>
   <div className="card border-info h-100">
    <div className="card-header text-bg-info">{ React.string("Normalised Verilog module") }</div>
    <div className="card-body">
     <div id="code-render">{ Pp.vmodule_str(state.vmodule, state.proc_env) }</div>
    </div>
   </div>
  </td>

  <td>
   <div className="card border-primary h-100">
    <div className="card-header text-bg-primary">{ React.string("Simulator state") }</div>
    <div className="card-body">
     <p id="simulation-time" onClick={ handle_time } className={ className_wrapper(time_active(state)) }>
       { React.string("Simulation time: " ++ Belt.Int.toString(state.time)) }
     </p>

     <p>{ React.string("Status: " ++ status_str(state.status)) }</p>

     <p>{ React.string("Environment:") }</p>
     <ul>{ React.array(env) }</ul>

     <p>{ React.string("Drivers (continuous assignments):") }</p>
     <ul>{ React.array(cont_env) }</ul>

     <p>{ React.string("Processes:") }</p>
     <ol>{ React.array(proc_env) }</ol>

     <p>{ React.string("Events:") }</p>
     <ul>{ React.array(events) }</ul>

     <p>{ React.string("Monitor:") }</p>
     <p>{ monitor }</p>
    </div>
   </div>
  </td>

  <td>
   <div className="card border-success h-100">
    <div className="card-header text-bg-success">{ React.string("Output") }</div>
    <div className="card-body">
     <pre>{ React.string(state.output) }</pre>
    </div>
   </div>
  </td>

  </tr>
  </tbody>
  </table>
}
