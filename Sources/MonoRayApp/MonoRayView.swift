import AppKit
import MonoRayCore
import SwiftUI
import UniformTypeIdentifiers

struct MonoRayView: View {
    @Bindable var vm: MonoRayViewModel
    @State private var isDropTargeted = false
    @State private var peekingOriginal = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topDeck.overlay(alignment: .bottom) { hairline }
                chamberView.overlay(alignment: .bottom) { hairline }
                controlDeck.overlay(alignment: .bottom) { hairline }
                triggerDeck
            }
            .background(MRTheme.chassisGradient)

            MRMatteGrainOverlay()
            MRDebugGridOverlay()
        }
        .frame(width: MRTheme.windowWidth, height: MRTheme.windowHeight)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in handleDrop(providers) }
    }

    private var hairline: some View { Rectangle().fill(MRTheme.hairline).frame(height: 1) }

    // MARK: - Top Strip (40 pt)

    private var topDeck: some View {
        HStack(spacing: 6) {
            ZStack {
                Circle().fill(MRTheme.recess).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(MRTheme.hairlineStrong, lineWidth: 0.75))
                Circle()
                    .fill(vm.isZapping ? MRTheme.rayVermilion : (vm.currentResult != nil ? MRTheme.plasmaMint : (vm.sourceURL != nil ? MRTheme.rayAmber : MRTheme.inkMuted.opacity(0.45))))
                    .frame(width: 5.5, height: 5.5)
            }

            Text("MONO RAY")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .tracking(1.0)
                .foregroundColor(MRTheme.ink)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button { DesktopMonoGun.shared.toggle() } label: {
                HStack(spacing: 3) {
                    Image(systemName: "scope").font(.system(size: 9.5, weight: .semibold))
                    Text("PISTOLA").font(.system(size: 9, weight: .semibold, design: .monospaced))
                }
                .frame(width: 58)
            }
            .buttonStyle(MRKeycapButtonStyle(isActive: DesktopMonoGun.shared.aiming, isCompact: true))
            .help("Disparar directamente sobre imagens no Desktop e Finder (⌥⌘M)")

            Button {
                vm.isMuted.toggle()
                if !vm.isMuted { MRSoundEngine.shared.playClick(pitch: 1.0) }
            } label: {
                Image(systemName: vm.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10))
                    .frame(width: 14)
            }
            .buttonStyle(MRKeycapButtonStyle(isCompact: true))
            .help(vm.isMuted ? "Ligar som do raio" : "Silenciar som do raio")
        }
        .padding(.horizontal, MRTheme.margin)
        .frame(height: 40)
    }

    // MARK: - Chamber (260 pt)

    private var chamberView: some View {
        ZStack {
            MRTheme.chamberGradient

            if vm.sourceURL == nil && vm.developedPreview == nil {
                emptyChamber.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                artworkStage
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(MRTheme.rayAmber, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(10)
                    .allowsHitTesting(false)
            }

            if vm.showChamberFlash {
                MRChamberFlash().id(vm.flashID).allowsHitTesting(false)
            }
        }
        .frame(height: 260)
    }

    private var emptyChamber: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .strokeBorder(isDropTargeted ? MRTheme.rayAmber : MRTheme.hairlineStrong, lineWidth: 1)
                    .frame(width: 78, height: 78)
                Circle()
                    .trim(from: 0, to: 0.5)
                    .fill(MRTheme.ink.opacity(0.14))
                    .frame(width: 56, height: 56)
                    .rotationEffect(.degrees(90))
                Circle()
                    .strokeBorder(MRTheme.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(width: 56, height: 56)
                Circle()
                    .fill(isDropTargeted ? MRTheme.rayVermilion : MRTheme.inkMuted.opacity(0.55))
                    .frame(width: 6, height: 6)
            }
            .frame(width: 84, height: 84)
            .scaleEffect(isDropTargeted ? 1.06 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: isDropTargeted)

            Text(vm.specLine)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(MRTheme.inkMuted)
                .frame(height: 14)

            HStack(spacing: 8) {
                Button { DesktopMonoGun.shared.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scope").font(.system(size: 9.5, weight: .semibold))
                        Text("Pistola (⌥⌘M)")
                    }
                }
                .buttonStyle(MRKeycapButtonStyle(isActive: DesktopMonoGun.shared.aiming, isCompact: true))

                Button("Escolher…") { vm.openFilePicker() }
                    .buttonStyle(MRKeycapButtonStyle(isCompact: true))

                Button("Colar (⌘V)") { vm.pasteFromClipboard() }
                    .buttonStyle(MRKeycapButtonStyle(isCompact: true))
            }
        }
        .padding(.horizontal, MRTheme.margin)
    }

    private var artworkStage: some View {
        VStack(spacing: 0) {
            ZStack {
                let shown = peekingOriginal ? vm.originalPreview : (vm.developedPreview ?? vm.originalPreview)
                if let img = shown {
                    let imgView = Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(MRTheme.hairlineStrong, lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                        .padding(14)

                    if let outURL = vm.currentResult?.outputURL, !peekingOriginal {
                        imgView.draggable(outURL)
                    } else {
                        imgView
                    }
                }

                VStack {
                    HStack {
                        if let res = vm.currentResult {
                            Text(peekingOriginal ? "ORIGINAL COR" : "\(res.stock.title) · \(res.width)×\(res.height)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.68)))
                        }
                        Spacer()
                    }
                    Spacer()
                }
                .padding(22)
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 6) {
                Text(vm.currentResult?.outputURL.lastPathComponent ?? vm.sourceURL?.lastPathComponent ?? "")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(MRTheme.inkSoft)
                    .lineLimit(1).truncationMode(.middle)

                Spacer(minLength: 4)

                Button { peekingOriginal.toggle() } label: {
                    Text(peekingOriginal ? "P&B" : "ORIG").font(.system(size: 9, weight: .semibold, design: .monospaced))
                }
                .buttonStyle(MRKeycapButtonStyle(isActive: peekingOriginal, isCompact: true))

                Button { vm.copyCurrentToClipboard() } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(MRKeycapButtonStyle(isCompact: true))
                    .disabled(vm.currentResult == nil).help("Copiar imagem (⌘C)")

                Button { vm.saveCurrent() } label: {
                    Image(systemName: vm.savedURL != nil ? "checkmark.circle.fill" : "square.and.arrow.down")
                        .foregroundColor(vm.savedURL != nil ? MRTheme.plasmaMint : nil)
                }
                .buttonStyle(MRKeycapButtonStyle(isCompact: true))
                .disabled(vm.currentResult == nil)
                .help(vm.savedURL != nil ? "Guardado · clica para mostrar no Finder" : "Guardar ao lado da original (⌘S) · ⌥-clique Guardar como…")

                Button { vm.clearChamber() } label: { Image(systemName: "xmark") }
                    .buttonStyle(MRKeycapButtonStyle(isCompact: true))
                    .help("Limpar câmara")
            }
            .padding(.horizontal, MRTheme.margin)
            .frame(height: 40)
            .background(MRTheme.chassis.opacity(0.65))
            .overlay(alignment: .top) { hairline }
        }
    }

    // MARK: - Control Bay (120 pt · alinhamento ao píxel do Arsenal)

    private var controlDeck: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 14)

            // Row 1 (y = 314...346, 32 pt): GRÃO (C1–C2) + MOLDURA (C3–C4)
            HStack(spacing: MRTheme.gutter) {
                Button { vm.toggleGrain() } label: {
                    HStack(spacing: 5) {
                        Text("GRÃO")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.grainEnabled ? .white : MRTheme.inkMuted)
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(vm.grainEnabled ? MRTheme.rayVermilion : MRTheme.recess))
                        Text(vm.grainEnabled ? "PRATA ON" : "LIMPO")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.5)
                            .foregroundColor(vm.grainEnabled ? MRTheme.ink : MRTheme.inkSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(width: MRTheme.twoColWidth, height: 32)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(vm.grainEnabled ? MRTheme.card : MRTheme.recess.opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(vm.grainEnabled ? MRTheme.ink : MRTheme.hairlineStrong, lineWidth: vm.grainEnabled ? 1.15 : 0.75))
                }
                .buttonStyle(.plain)

                Button { vm.toggleBorder() } label: {
                    HStack(spacing: 5) {
                        Text("PAPEL")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.borderEnabled ? .white : MRTheme.inkMuted)
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(vm.borderEnabled ? MRTheme.rayVermilion : MRTheme.recess))
                        Text(vm.borderEnabled ? "MOLD. 2%" : "SEM MOLD.")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.5)
                            .foregroundColor(vm.borderEnabled ? MRTheme.ink : MRTheme.inkSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(width: MRTheme.twoColWidth, height: 32)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(vm.borderEnabled ? MRTheme.card : MRTheme.recess.opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(vm.borderEnabled ? MRTheme.ink : MRTheme.hairlineStrong, lineWidth: vm.borderEnabled ? 1.15 : 0.75))
                }
                .buttonStyle(.plain)
            }

            Spacer().frame(height: 16)

            // Row 2 (y = 362...406, 44 pt): 3 películas (92 pt × 3 + 12 pt × 2 = 300 pt)
            HStack(spacing: 12) {
                ForEach(FilmStock.allCases) { stock in
                    let isSelected = vm.selectedStock == stock
                    Button { vm.selectStock(stock) } label: {
                        VStack(spacing: 2) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(isSelected ? MRTheme.rayVermilion : MRTheme.hairlineStrong)
                                    .frame(width: 5, height: 5)
                                Text(stock.title)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .tracking(0.6)
                                    .foregroundColor(isSelected ? MRTheme.ink : MRTheme.inkSoft)
                            }
                            Text(stock.subtitle)
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundColor(MRTheme.inkMuted)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? MRTheme.card : MRTheme.recess.opacity(0.85)))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(isSelected ? MRTheme.ink : MRTheme.hairlineStrong, lineWidth: isSelected ? 1.25 : 0.75))
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer().frame(height: 14)
        }
        .padding(.horizontal, MRTheme.margin)
        .frame(height: 120)
    }

    // MARK: - Trigger Deck (60 pt)

    private var triggerDeck: some View {
        HStack(spacing: MRTheme.gutter) {
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.statusBanner != nil ? "PELÍCULA" : "CÓPIAS")
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .tracking(0.9)
                    .foregroundColor(MRTheme.inkMuted)
                Text(vm.statusBanner ?? (vm.lifetimePrints == 0 ? "Pronto" : "\(vm.lifetimePrints) reveladas"))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(MRTheme.ink)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(width: MRTheme.twoColWidth, alignment: .leading)

            Button {
                peekingOriginal = false
                vm.zapCurrent()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: vm.isZapping ? "sparkles" : "bolt.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(vm.isZapping ? "A REVELAR…" : (vm.currentResult == nil ? "ZAP!" : "REVELAR"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(MRZapTriggerButtonStyle())
            .frame(width: MRTheme.twoColWidth)
            .disabled(!vm.canZap)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Revelar em preto e branco (⌘↩)")
        }
        .padding(.horizontal, MRTheme.margin)
        .frame(height: 60)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let u = item as? URL { url = u }
                if let url { Task { @MainActor in vm.loadSourceURL(url, autoFire: true) } }
            }
            return true
        }
        return false
    }
}

private struct MRChamberFlash: View {
    @State private var opacity: Double = 0.36
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.42)).opacity(opacity)
            .onAppear { withAnimation(.easeOut(duration: 0.22)) { opacity = 0 } }
    }
}
