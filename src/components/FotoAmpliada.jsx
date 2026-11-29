function FotoAmpliada({ foto, descricao }) {
  return (
    <figure className="flex flex-col gap-2">
      <img
        src={foto.url}
        alt={descricao}
        width={foto.largura}
        height={foto.altura}
        decoding="async"
        className="h-auto max-h-[60vh] w-full rounded-2xl bg-borda object-contain"
      />
      {foto.legenda && <figcaption className="font-semibold">{foto.legenda}</figcaption>}
    </figure>
  )
}

export default FotoAmpliada
