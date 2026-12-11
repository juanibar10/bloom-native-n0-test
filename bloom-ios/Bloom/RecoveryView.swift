import UIKit

/// Shown instead of a blank page when Bloom cannot be reached. Uses system colours (light/dark) and the Bloom mark.
final class RecoveryView: UIView {
    enum Reason { case offline, server, secure, notConfigured }

    var onRetry: (() -> Void)?
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let button = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(named: "LaunchBackground") ?? .systemBackground
        let mark = UIImageView(image: UIImage(named: "BloomMark"))
        mark.contentMode = .scaleAspectFit
        mark.widthAnchor.constraint(equalToConstant: 72).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 72).isActive = true
        titleLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        messageLabel.font = .systemFont(ofSize: 16)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        var config = UIButton.Configuration.filled()
        config.title = "Reintentar"
        config.cornerStyle = .capsule
        config.baseBackgroundColor = UIColor(red: 0.11, green: 0.10, blue: 0.11, alpha: 1)
        config.baseForegroundColor = UIColor(red: 0.97, green: 0.89, blue: 0.89, alpha: 1)
        button.configuration = config
        button.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        let footer = UILabel()
        footer.font = .systemFont(ofSize: 12)
        footer.textColor = .tertiaryLabel
        footer.text = "Bloom iOS \(BloomConfig.containerVersion) (\(BloomConfig.containerBuild))"
        let stack = UIStackView(arrangedSubviews: [mark, titleLabel, messageLabel, spinner, button, footer])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.setCustomSpacing(28, after: messageLabel)
        stack.setCustomSpacing(40, after: button)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -32),
        ])
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ reason: Reason) {
        spinner.stopAnimating()
        button.isEnabled = true
        button.isHidden = reason == .notConfigured
        switch reason {
        case .offline:
            titleLabel.text = "Sin conexión a Internet"
            messageLabel.text = "Comprueba tu conexión Wi-Fi o de datos. Bloom se recuperará solo cuando vuelva, y tu sesión se conserva."
        case .server:
            titleLabel.text = "Bloom no responde"
            messageLabel.text = "Tienes conexión, pero el servidor de Bloom no está disponible ahora (puede estar apagado o reiniciándose). Tu sesión y tus datos siguen a salvo."
        case .secure:
            titleLabel.text = "Conexión no segura"
            messageLabel.text = "No se pudo verificar la identidad del servidor de Bloom, así que no se ha abierto. No se aceptan certificados no válidos."
        case .notConfigured:
            titleLabel.text = "Bloom no está configurada"
            messageLabel.text = "Esta instalación no tiene dirección de servidor. Hay que firmarla de nuevo con la herramienta de distribución."
        }
        isHidden = false
    }

    func hide() { isHidden = true }

    func showBusy() { button.isEnabled = false; spinner.startAnimating() }

    @objc private func retryTapped() { showBusy(); onRetry?() }
}
