// SPDX-License-Identifier: GPL-3.0-only
import com.google.zxing.qrcode.decoder.Version;
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel;
import com.google.zxing.*;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.nio.file.*;
import java.util.*;
class QRSpec {
  public static void main(String[] args) throws Exception {
    if (args.length>0) {
      int count=0;
      for(String line : Files.readAllLines(Path.of(args[0]))) {
        String[] pair=line.split(" ",2);
        byte[] cells=Base64.getDecoder().decode(pair[1]);int side=(int)Math.sqrt(cells.length);
        int w=(side+8)*6;
        int[] bits=new int[w*w];Arrays.fill(bits,-1);
        for(int y=0;y<side*6;y++)for(int x=0;x<side*6;x++) if(cells[y/6*side+x/6]!=0)bits[(y+24)*w+x+24]=0xff14213d;
        com.google.zxing.common.BitMatrix grid=new com.google.zxing.common.BitMatrix(side);
        for (int i=0;i<cells.length;i++) if(cells[i]!=0) grid.set(i%side,i/side);
        var decoded = new com.google.zxing.qrcode.decoder.Decoder().decode(grid);
        if(decoded.getErrorsCorrected()!=0)throw new Error("nonzero corrected "+count);
        String found=decoded.getText();
        try {
          var buffered=new BinaryBitmap(new HybridBinarizer(new RGBLuminanceSource(w,w,bits)));
          var value=new QRCodeReader().decode(buffered,Map.of(DecodeHintType.TRY_HARDER,true)).getText();
          if(!value.equals(found))throw new Error("detector mismatch "+count);
        } catch (ReaderException err) {var pure=new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(new RGBLuminanceSource(w,w,bits))),Map.of(DecodeHintType.PURE_BARCODE,true)).getText(); if (!found.equals(pure)) throw new Error("Wrong pure");}

        if(!Arrays.equals(found.getBytes("UTF-8"),Base64.getDecoder().decode(pair[0])))throw new Error("Bad roundtrip "+side);
        count++;
      }
      System.out.println("Harmony matrix decode exact "+count);return;
    }
    for(ErrorCorrectionLevel level: ErrorCorrectionLevel.values()) {
      List<Integer> ecc=new ArrayList<>(),blocks=new ArrayList<>();
      for(int i=1;i<=40;i++) {
        Version.ECBlocks e=Version.getVersionForNumber(i).getECBlocksForLevel(level);
        ecc.add(e.getECCodewordsPerBlock());blocks.add(e.getNumBlocks());
      }
      System.out.println(level+"/"+ecc+"/"+blocks);
    }
  }
}
