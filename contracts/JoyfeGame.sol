// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice Funciones de JoyfeToken que usa JoyfeGame.
/// @dev Si en tu JoyfeToken la función de mintear se llama distinto, cambia el nombre aquí.
interface IJoyfeToken is IERC20 {
    function mint(address to, uint256 amount) external;
}

/// @notice Funciones de JoyfeWhitelist que usa JoyfeGame.
/// @dev Los nombres coinciden con los de JoyfeWhitelist (permitir, banear, isAllowed, isBanned).
interface IJoyfeWhitelist {
    function permitir(address cuenta) external;
    function banear(address cuenta) external;
    function isAllowed(address cuenta) external view returns (bool);
    function isBanned(address cuenta) external view returns (bool);
}

/// @title JoyfeGame
/// @author Pablo
/// @notice Punto de entrada del juego: alta de jugadores, swap ETH→JOY,
///         catálogo de ítems, compra de ítems y regalo de ítems.
/// @dev Llama a JoyfeWhitelist (quién puede jugar) y a JoyfeToken (mint y cobro en JOY)
///      a través de las interfaces IJoyfeWhitelist e IJoyfeToken.
///      El ETH recibido se envía solo al owner cuando el saldo llega al umbral (F-9).
contract JoyfeGame is Ownable {
    // ─────────────────────────── Declaración de tipos ──────────────────────────

    /// @notice Perfil de un jugador. Solo datos de juego, nada personal.
    struct Jugador {
        string nick;             // alias elegido por el jugador
        uint256 fechaAlta;       // block.timestamp del registro
        uint256 itemsComprados;  // número de ítems comprados
        bool registrado;         // true si ya se ha registrado
    }

    /// @notice Ítem del catálogo.
    struct Item {
        string nombre;  // nombre del ítem
        uint256 precio; // precio en JOY (unidades mínimas, 18 decimales)
        uint256 stock;  // unidades disponibles
        bool activo;    // si se puede comprar o no
    }

    // ─────────────────────────── Variables de estado ───────────────────────────

    /// @notice Tipo de cambio fijo: 1 ETH = 1.000 JOY (F-5).
    /// @dev ETH y JOY tienen 18 decimales, así que basta con multiplicar los wei por 1000.
    uint256 public constant TASA_CAMBIO = 1000;

    /// @notice Longitud máxima del nick en bytes.
    uint256 public constant MAX_LONGITUD_ALIAS = 32;

    /// @notice Contrato del token JOY.
    IJoyfeToken public immutable token;

    /// @notice Contrato de la whitelist.
    IJoyfeWhitelist public immutable whitelist;

    /// @notice Saldo en wei a partir del cual el ETH se envía al owner (F-9).
    uint256 public immutable umbralRetirada;

    /// @dev Perfil de cada jugador.
    mapping(address => Jugador) private _jugadores;

    /// @dev Inventario: jugador => id del ítem => unidades que tiene.
    mapping(address => mapping(uint256 => uint256)) private _inventario;

    /// @dev Catálogo de ítems. El id de un ítem es su posición en el array.
    Item[] private _items;

    // ───────────────────────────────── Eventos ─────────────────────────────────

    event JugadorDadoDeAlta(address indexed jugador);
    event JugadorExpulsado(address indexed jugador);
    event JugadorRegistrado(address indexed jugador, string nick);
    event TokensComprados(address indexed jugador, uint256 ethPagado, uint256 joyRecibido);
    event FondosRetirados(address indexed owner, uint256 cantidad);
    event ItemCreado(uint256 indexed itemId, string nombre, uint256 precio, uint256 stock);
    event ItemEstadoCambiado(uint256 indexed itemId, bool activo);
    event ItemComprado(address indexed jugador, uint256 indexed itemId, uint256 precio);
    event ItemRegalado(address indexed de, address indexed para, uint256 indexed itemId);

    // ────────────────────────── Errores personalizados ─────────────────────────

    error DireccionInvalida();
    error UmbralInvalido();
    error JugadorNoPermitido(address jugador);
    error JugadorBaneado(address jugador);
    error JugadorYaRegistrado(address jugador);
    error JugadorNoRegistrado(address jugador);
    error AliasInvalido();
    error CantidadCero();
    error RetiradaFallida();
    error PagoFallido();
    error NombreInvalido();
    error ItemNoExiste(uint256 itemId);
    error ItemInactivo(uint256 itemId);
    error SinStock(uint256 itemId);
    error ItemNoEnInventario(uint256 itemId);
    error AutoRegalo();

    // ──────────────────────────────── Modificadores ────────────────────────────

    /// @dev Modificador propio: quien llama debe estar registrado y no baneado.
    modifier onlyRegisteredPlayer() {
        _comprobarJugadorActivo(msg.sender);
        _;
    }

    /// @dev Comprueba que el id corresponde a un ítem del catálogo.
    modifier itemExiste(uint256 itemId) {
        if (itemId >= _items.length) revert ItemNoExiste(itemId);
        _;
    }

    // ───────────────────────────────── Funciones ───────────────────────────────

    /// @notice Despliega el juego. Quien despliega es el owner y recibe el ETH.
    /// @param tokenAddress Dirección de JoyfeToken ya desplegado.
    /// @param whitelistAddress Dirección de JoyfeWhitelist ya desplegado.
    /// @param umbral Umbral de retirada en wei (pruebas: 0,01 ETH = 10000000000000000).
    constructor(address tokenAddress, address whitelistAddress, uint256 umbral) Ownable(msg.sender) {
        if (tokenAddress == address(0) || whitelistAddress == address(0)) revert DireccionInvalida();
        if (umbral == 0) revert UmbralInvalido();
        token = IJoyfeToken(tokenAddress);
        whitelist = IJoyfeWhitelist(whitelistAddress);
        umbralRetirada = umbral;
    }

    /// @notice Si un jugador registrado envía ETH directamente al contrato,
    ///         se trata igual que `comprarJoy` (F-5 y F-9).
    receive() external payable onlyRegisteredPlayer {
        _swap();
    }

    // ── Administración (owner) ──

    /// @notice Da de alta a un jugador en la whitelist (F-3).
    /// @dev Revierte con DireccionInvalida si se pasa la dirección 0.
    function permitirJugador(address jugador) external onlyOwner {
        if (jugador == address(0)) revert DireccionInvalida();
        whitelist.permitir(jugador);
        emit JugadorDadoDeAlta(jugador);
    }

    /// @notice Banea a un jugador en la whitelist (F-3).
    function banearJugador(address jugador) external onlyOwner {
        if (jugador == address(0)) revert DireccionInvalida();
        whitelist.banear(jugador);
        emit JugadorExpulsado(jugador);
    }

    /// @notice Añade un ítem al catálogo, activo desde el principio (F-6).
    /// @param nombre Nombre del ítem.
    /// @param precio Precio en unidades mínimas de JOY (1 JOY = 10^18).
    /// @param stock Unidades disponibles.
    /// @return itemId Id del ítem creado.
    function crearItem(string calldata nombre, uint256 precio, uint256 stock)
        external
        onlyOwner
        returns (uint256 itemId)
    {
        if (bytes(nombre).length == 0) revert NombreInvalido();
        itemId = _items.length;
        _items.push(Item({nombre: nombre, precio: precio, stock: stock, activo: true}));
        emit ItemCreado(itemId, nombre, precio, stock);
    }

    /// @notice Activa o desactiva un ítem del catálogo (F-6).
    function setItemActivo(uint256 itemId, bool activo) external onlyOwner itemExiste(itemId) {
        _items[itemId].activo = activo;
        emit ItemEstadoCambiado(itemId, activo);
    }

    // ── Jugadores ──

    /// @notice Una dirección permitida se registra con un nick (F-4).
    /// @dev No guardar datos personales: solo un nick de 1 a 32 bytes.
    function registrarJugador(string calldata nick) external {
        if (whitelist.isBanned(msg.sender)) revert JugadorBaneado(msg.sender);
        if (!whitelist.isAllowed(msg.sender)) revert JugadorNoPermitido(msg.sender);
        if (_jugadores[msg.sender].registrado) revert JugadorYaRegistrado(msg.sender);
        uint256 longitud = bytes(nick).length;
        if (longitud == 0 || longitud > MAX_LONGITUD_ALIAS) revert AliasInvalido();

        _jugadores[msg.sender] = Jugador({
            nick: nick,
            fechaAlta: block.timestamp,
            itemsComprados: 0,
            registrado: true
        });
        emit JugadorRegistrado(msg.sender, nick);
    }

    /// @notice Cambia ETH por JOY al tipo fijo 1 ETH = 1.000 JOY (F-5).
    /// @dev Después del mint comprueba el umbral y, si se alcanza, envía el ETH al owner (F-9).
    function comprarJoy() external payable onlyRegisteredPlayer {
        _swap();
    }

    /// @notice Compra un ítem pagando con JOY (F-7).
    /// @dev Antes el jugador debe hacer `approve(JoyfeGame, precio)` en JoyfeToken.
    ///      Orden checks-effects-interactions: primero comprobaciones, luego se
    ///      actualiza el estado y al final se llama al token.
    function comprarItem(uint256 itemId) external onlyRegisteredPlayer itemExiste(itemId) {
        Item storage item = _items[itemId];
        // Checks
        if (!item.activo) revert ItemInactivo(itemId);
        if (item.stock == 0) revert SinStock(itemId);
        // Effects
        item.stock -= 1;
        _inventario[msg.sender][itemId] += 1;
        _jugadores[msg.sender].itemsComprados += 1;
        // Interactions: los JOY van al owner. Si no hay allowance o saldo, revierte todo.
        bool pagado = token.transferFrom(msg.sender, owner(), item.precio);
        if (!pagado) revert PagoFallido();
        emit ItemComprado(msg.sender, itemId, item.precio);
    }

    /// @notice F-10: regala una unidad de un ítem de tu inventario a otro jugador.
    /// @param itemId Id del ítem que se regala.
    /// @param destinatario Jugador registrado y no baneado que lo recibe.
    function regalarItem(uint256 itemId, address destinatario)
        external
        onlyRegisteredPlayer
        itemExiste(itemId)
    {
        if (destinatario == msg.sender) revert AutoRegalo();
        _comprobarJugadorActivo(destinatario);
        if (_inventario[msg.sender][itemId] == 0) revert ItemNoEnInventario(itemId);

        _inventario[msg.sender][itemId] -= 1;
        _inventario[destinatario][itemId] += 1;
        emit ItemRegalado(msg.sender, destinatario, itemId);
    }

    // ── Consultas (F-8) ──

    /// @notice Devuelve el perfil de un jugador.
    function getPerfil(address jugador) external view returns (Jugador memory) {
        return _jugadores[jugador];
    }

    /// @notice Devuelve el inventario: en la posición i, cuántas unidades tiene del ítem i.
    function getInventario(address jugador) external view returns (uint256[] memory cantidades) {
        uint256 total = _items.length;
        cantidades = new uint256[](total);
        for (uint256 i = 0; i < total; i++) {
            cantidades[i] = _inventario[jugador][i];
        }
    }

    /// @notice Devuelve cuántas unidades de un ítem tiene un jugador.
    function getCantidadItem(address jugador, uint256 itemId) external view returns (uint256) {
        return _inventario[jugador][itemId];
    }

    /// @notice Devuelve los datos de un ítem del catálogo.
    function getItem(uint256 itemId) external view itemExiste(itemId) returns (Item memory) {
        return _items[itemId];
    }

    /// @notice Número de ítems del catálogo.
    function totalItems() external view returns (uint256) {
        return _items.length;
    }

    // ── Internas / privadas ──

    /// @dev Lógica del swap compartida por `comprarJoy` y `receive`.
    function _swap() private {
        if (msg.value == 0) revert CantidadCero();
        uint256 cantidadJoy = msg.value * TASA_CAMBIO;
        token.mint(msg.sender, cantidadJoy);
        emit TokensComprados(msg.sender, msg.value, cantidadJoy);
        _retirarSiSuperaUmbral();
    }

    /// @dev F-9: si el saldo llega al umbral, se envía TODO el ETH al owner.
    ///      Se usa `call` (recomendado frente a transfer/send) y se comprueba el resultado.
    ///      Si el envío falla, revierte toda la transacción (el swap también).
    function _retirarSiSuperaUmbral() private {
        uint256 saldo = address(this).balance;
        if (saldo >= umbralRetirada) {
            address destino = owner();
            (bool ok, ) = payable(destino).call{value: saldo}("");
            if (!ok) revert RetiradaFallida();
            emit FondosRetirados(destino, saldo);
        }
    }

    /// @dev Revierte si `jugador` está baneado o no está registrado.
    function _comprobarJugadorActivo(address jugador) private view {
        if (whitelist.isBanned(jugador)) revert JugadorBaneado(jugador);
        if (!_jugadores[jugador].registrado) revert JugadorNoRegistrado(jugador);
    }
}
