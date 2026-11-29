import SwiftUI

struct PairedComputersView:View {
    @ObservedObject var model:AppModel
    @State private var editing:PairedComputer?
    @State private var deleting:PairedComputer?
    @State private var name=""
    private var writable:Bool {model.state.computerManagement && !model.state.recording && !model.computersLoading}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("已配对电脑",systemImage:"desktopcomputer").font(.system(size:13,weight:.semibold)).foregroundStyle(Palette.accent)
                Spacer()
                if model.computersLoading {ProgressView().controlSize(.small)}
                Button("刷新") {model.refreshComputers()}.buttonStyle(.borderless).disabled(!writable)
            }
            if model.computers.isEmpty {
                Text(model.state.computerManagement ? "正在读取设备上的配对记录…":"将设备切到本机后，可管理已配对电脑。")
                    .font(.system(size:12)).foregroundStyle(Palette.muted)
            }
            ForEach(model.computers) { row in
                HStack(spacing:12) {
                    Image(systemName:"laptopcomputer").foregroundStyle(Palette.muted)
                    VStack(alignment:.leading,spacing:4) {
                        Text(row.title).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                        if row.current {Text("当前输入电脑").font(.system(size:10)).foregroundStyle(Palette.accent)}
                    }
                    Spacer(minLength:8)
                    Toggle("Agent 提醒",isOn:Binding(get:{row.alerts},set:{ value in
                        var next=row
                        if next.name.isEmpty {next.name=next.title}
                        next.alerts=value;model.changeComputer(next)
                    })).toggleStyle(.switch).controlSize(.small).font(.system(size:11)).disabled(!writable)
                    Button {name=row.title;editing=row} label:{Image(systemName:"pencil")}.buttonStyle(.borderless).help("修改电脑显示名称").disabled(!writable)
                    Button {deleting=row} label:{Image(systemName:"trash")}.buttonStyle(.borderless).foregroundStyle(Palette.muted).help("解除配对").disabled(!writable)
                }.padding(.vertical,5)
                if row.id != model.computers.last?.id {Divider().overlay(Palette.line)}
            }
            if !model.computerMessage.isEmpty {Text(model.computerMessage).font(.system(size:11)).foregroundStyle(.orange)}
            if !model.computers.isEmpty && !model.state.computerManagement {
                Text("将设备切到本机后可修改。名单保存在设备上。").font(.system(size:11)).foregroundStyle(Palette.muted)
            }
        }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
         .background(Palette.surface,in:RoundedRectangle(cornerRadius:16))
         .overlay(RoundedRectangle(cornerRadius:16).stroke(Palette.line,lineWidth:1))
         .onAppear{if model.state.computerManagement {model.refreshComputers()}}
         .sheet(item:$editing) { row in
             VStack(alignment:.leading,spacing:18) {
                 Text("电脑显示名称").font(.headline)
                 TextField("电脑名称",text:$name).textFieldStyle(.roundedBorder).onSubmit{save(row)}
                 Text("设备显示："+PairedComputer.label(name)).font(.caption).foregroundStyle(Palette.muted)
                 HStack {Spacer();Button("取消"){editing=nil}.keyboardShortcut(.cancelAction)
                     Button("保存"){save(row)}.keyboardShortcut(.defaultAction).disabled(!PairedComputer.validName(name))}
             }.padding(26).frame(width:420)
         }
         .alert("解除配对？",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),presenting:deleting) { row in
             Button("取消",role:.cancel){deleting=nil}
             Button("解除配对",role:.destructive){model.changeComputer(row,remove:true);deleting=nil}
         } message:{row in Text("“\(row.title)”将无法输入或发送提醒。再次使用需要在设备上重新确认。")}
    }
    private func save(_ row:PairedComputer) {
        guard PairedComputer.validName(name) else{return}
        var value=row;value.name=name;model.changeComputer(value);editing=nil
    }
}
