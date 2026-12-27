/// Common Roman-script Hindi words. An English spell checker doesn't know them, so without
/// this list a correction could turn an everyday word like "kal" into an automatic swap.
public enum HinglishWords {
    public static let common: Set<String> = Set("""
    aa aaj aana aap aapka aapke aapki aapko aata aate aati ab abhi accha achha agar agla agle aisa aise aisi aja \
    andar apna apne apni aur baad baar baat baje bahar bahut bas batao batana bata bhai bhej bhejo bhejna bhi \
    bilkul bol bolo bola bolna chahiye chal chalo chalega chalta dekh dekha dekho dekhna de dena deta di din diya \
    do dono dost ek fir gaya gaye gayi ghar ha haan hai hain ho hoga hogi hona hota hote hoti hu hua hui hum humara \
    humare humari humein hun is iska iske iski isko isliye itna jaa jaana jab jaisa jaise jaldi jana jao jata \
    jate jati ji jo ka kab kabhi kaha kahan kaho kaisa kaise kaisi kal kam kar karke karna karne karni karo karta \
    karte karti karunga karungi kaun ke khana ki kitna kitne kitni kiya kiye ko koi kripya kuch kya kyu kyun kyunki \
    lag laga lagta le lekin lekar lena liya liye lo log main matlab me mein mera mere meri mil mila milna milte \
    mujhe na nahi nahin namaste naya ne par pata pe pehle phir poora pura raha rahe rahi rakh rakho sab sabhi sahi \
    sakta sakte sakti samajh samay se shayad shaam sirf subah suno ta tab tak teen tera theek thik tha the thi thoda \
    to toh tum tumhara tumhe unka unke unki unko us uska uske uski usko vah vahi waha wahan wala wale wali wapas \
    woh wo ya yaar yah yaha yahan yahi ye yeh zaroor zyada
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
