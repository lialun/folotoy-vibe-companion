import AppKit
import SwiftUI
import QuartzCore

/// A transient result label, separate from application activation and input.
/// Both the window and its content ignore pointer events.
final class ComputerSwitchToast {
    private final class Panel:NSPanel {
        override var canBecomeKey:Bool {false}
        override var canBecomeMain:Bool {false}
    }
    private var panel:Panel?
    private var dismissal:DispatchWorkItem?
    private var generation:UInt=0
    func show(_ message:String) {
        guard !message.isEmpty,let screen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main else{return}
        generation &+= 1;let current=generation
        dismissal?.cancel()
        let visible=screen.visibleFrame
        let measured=(message as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium)]).width
        let width=min(max(132,ceil(measured)+32),max(32,visible.width-32))
        let frame=NSRect(x:visible.midX-width/2,y:visible.maxY-18-32,width:width,height:32)
        let window:Panel
        if let panel {window=panel} else {
            window=Panel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            window.level = .statusBar;window.isFloatingPanel=true
            window.hidesOnDeactivate=false;window.isReleasedWhenClosed=false
            window.backgroundColor = .clear;window.isOpaque=false;window.hasShadow=false
            window.ignoresMouseEvents=true;window.animationBehavior = .none
            window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            panel=window
        }
        window.contentView=NSHostingView(rootView:Text(message)
            .font(.system(size:13,weight:.medium)).foregroundStyle(.white.opacity(0.94))
            .lineLimit(1).padding(.horizontal,16).frame(width:width,height:32)
            .background(.black.opacity(0.42),in:Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.09),lineWidth:0.5))
            .allowsHitTesting(false))
        window.setFrame(frame,display:true)
        if !window.isVisible {window.alphaValue=0;window.orderFrontRegardless()}
        NSAnimationContext.runAnimationGroup { context in
            context.duration=0.12;context.timingFunction=CAMediaTimingFunction(name:.easeOut)
            window.animator().alphaValue=1
        }
        let work=DispatchWorkItem { [weak self] in
            guard let self,self.generation==current,let window=self.panel else{return}
            NSAnimationContext.runAnimationGroup({ context in
                context.duration=0.18;context.timingFunction=CAMediaTimingFunction(name:.easeIn)
                window.animator().alphaValue=0
            },completionHandler:{ [weak self] in
                guard let self,self.generation==current else{return};self.panel?.orderOut(nil)
            })
        }
        dismissal=work;DispatchQueue.main.asyncAfter(deadline:.now()+1,execute:work)
    }
    func hide() {
        generation &+= 1;dismissal?.cancel();dismissal=nil;panel?.orderOut(nil)
    }
}
